// chromium.mjs — بيشغّل أداة (common.js + tool.js من stdin) على Chromium عن طريق Playwright، للأجهزة اللي مفيهاش ego lite
// (Windows جوه WSL2، Linux). نفس الـ API اللي الأدوات بتستخدمه من ego-browser: taskSpace = تاب ثابت لكل أداة.
// Chromium واحد بيفضل شغّال ببروفايل ثابت (~/amzhunter/browser/profile، فيه لوجين Helium) و CDP على 127.0.0.1:AMZ_CDP_PORT؛
// كل أداة بتتوصل بيه وتقفل الاتصال بس. headless دايمًا (2026-12-10: بشباك والشاشة نايمة مفيش frames، فالكليك
// والسكرينشوت بيعلّقوا)؛ AMZ_HEADLESS=0 = بشباك، لحد يكمّل خطوة بإيده (tools/browser-window.sh).
// config/browser.json (اختياري، لكل تسطيبة): {"args": ["--flag", ...]} بتتضاف لتشغيل Chromium.
import { chromium } from "playwright";
import { spawn } from "node:child_process";
import { readFile, writeFile, rm, mkdir } from "node:fs/promises";
import { pathToFileURL } from "node:url";

const ROOT = `${process.env.HOME}/amzhunter`;
const PORT = Number(process.env.AMZ_CDP_PORT || 9333);
const SPACES = `${ROOT}/state/chromium-spaces.json`;

async function connect() {
  const url = `http://127.0.0.1:${PORT}`;
  try { return await chromium.connectOverCDP(url, { timeout: 5000 }); } catch {}
  const cfg = JSON.parse(await readFile(`${ROOT}/config/browser.json`, "utf8").catch(() => "{}"));
  const screen = process.env.AMZ_HEADLESS === "0";
  await mkdir(`${ROOT}/browser/profile`, { recursive: true });
  let failed = null;
  spawn(process.env.AMZ_CHROMIUM || chromium.executablePath(), [
    `--remote-debugging-port=${PORT}`, `--user-data-dir=${ROOT}/browser/profile`, "--no-first-run",
    "--no-default-browser-check", "--window-size=1280,1000",
    // زي Playwright: من غير keyring/Keychain حقيقي، وإلا بيعلّق (launchd، سيرفر من غير keyring، HOME تاني)
    "--password-store=basic", "--use-mock-keychain",
    // زي Playwright برضه: شباك متصغّر أو متغطّي أو شاشة مطفية مايوقفش الرسم والتايمرز، وإلا الكليك والسكرينشوت بيعلّقوا
    // (2026-12-10 على الماك: كليك Deliver to فضل مستني 15 ث والسكرينشوت مانزلش)
    "--disable-backgrounding-occluded-windows", "--disable-renderer-backgrounding", "--disable-background-timer-throttling",
    ...(screen ? [] : ["--headless=new"]), ...(cfg.args ?? []),
    "about:blank"], { detached: true, stdio: "ignore" }).on("error", (e) => { failed = e; }).unref();
  for (let i = 0; i < 30 && !failed; i++) {
    await new Promise((ok) => setTimeout(ok, 1000));
    try { return await chromium.connectOverCDP(url, { timeout: 5000 }); } catch {}
  }
  throw new Error(failed ? `Chromium could not start (${failed.code} ${failed.path}): run npx playwright install chromium`
    : `Chromium did not start on port ${PORT}`);
}

const browser = await connect();
const ctx = browser.contexts()[0];

async function targetId(page) {
  const s = await ctx.newCDPSession(page);
  try { return (await s.send("Target.getTargetInfo")).targetInfo.targetId; } finally { await s.detach().catch(() => {}); }
}

// أوامر ego اللي مش في Playwright: loc=role:button[name="..."]، و {label} في الكليك، و page.fetch و page.cdp
function enrich(page, label) {
  const loc = (sel) => {
    const m = /^loc=role:(\w+)\[name="(.*)"\]$/.exec(sel);
    return (m ? page.getByRole(m[1], { name: m[2] }) : page.locator(sel)).first();
  };
  const strip = ({ label: _, ...o } = {}) => o;
  page.click = (sel, o) => loc(sel).click(strip(o));
  page.fill = (sel, v, o) => loc(sel).fill(v, strip(o));
  page.press = (sel, k, o) => loc(sel).press(k, strip(o));
  // نفس كوكيز المتصفح ومن غير CORS، زي ego: {status, headers, body}
  page.fetch = async (url, { headers, timeout, method, body } = {}) => {
    const r = await page.request.fetch(new URL(url, page.url()).href, { headers, timeout, method, data: body });
    return { status: r.status(), headers: r.headers(), body: await r.text() };
  };
  page.cdp = async (m, p) => (page.amzCdp ??= await ctx.newCDPSession(page)).send(m, p);
  page.label = label;
  return page;
}

// ponytail: ملف الأسماء ممكن اتنين يكتبوه في نفس اللحظة؛ الأسوأ تاب زيادة بيتفتح مرة
globalThis.listTaskSpaces = async () => [];
globalThis.taskSpace = async (name) => {
  const map = JSON.parse(await readFile(SPACES, "utf8").catch(() => "{}"));
  let page = null;
  for (const p of ctx.pages()) if (map[name] && (await targetId(p).catch(() => null)) === map[name]) page = p;
  if (!page) {
    page = await ctx.newPage();
    const now = JSON.parse(await readFile(SPACES, "utf8").catch(() => "{}"));
    await writeFile(SPACES, JSON.stringify({ ...now, [name]: await targetId(page) }));
  }
  enrich(page, name);
  return {
    spaceId: name,
    pages: async () => [page],
    tabs: async () => [],
    adopt: async (p) => p,
    page: () => page,
    newPage: async () => enrich(await ctx.newPage(), name + " extra"),
    finish: async () => {},                                       // التاب بيفضل مفتوح للمرة الجاية
    handOff: async () => { await page.bringToFront().catch(() => {}); },   // HUMAN: الشباك قدام اللي هيكمّل بإيده
  };
};
globalThis.claimTaskSpace = globalThis.takeOverTaskSpace = globalThis.taskSpace;

// الأداة نفسها: top-level await زي ego-browser nodejs
let code = "";
for await (const chunk of process.stdin) code += chunk;
const file = `${ROOT}/state/run-${process.pid}.mjs`;
await writeFile(file, code);
try {
  await import(pathToFileURL(file).href);
} finally {
  await rm(file, { force: true });
}
process.exit(0);   // بيقفل الاتصال بس؛ Chromium بيفضل شغّال
