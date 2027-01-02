// common.js — بيتلزق قبل ملف كل أداة (cat common.js tool.js | ego-browser nodejs)
const fs = await import("node:fs/promises");
const ROOT = `${process.env.HOME}/amzhunter`;

class Done extends Error {}
const human = (msg) => { throw new Done("HUMAN: " + msg); };
const fail = (msg) => { throw new Done("ERROR: " + msg); };
const rest = (msg) => { throw new Done("WAIT: " + msg); };   // مش عطل: الأداة تستنى (exit 3 في _run.sh)
const oneLine = (s) => String(s ?? "").replace(/\s+/g, " ").trim().slice(0, 300);

// الأونر (2026-12-15): البوت مايعديش 50 بحث Cerebro في أي 24 ساعة. رقم ثابت، مالوش إعداد ولا متغيّر بيئة (الأونر، 2026-12-30).
// البحث بيتعدّ ويتسجل هنا قبل الضغط على Get Keywords، فبحث فشل بعد الضغط محسوب برضه، ومفيش طريق للزرار من غير العدّ.
// tools/cerebro-left.sh بيعدّ نفس الملف قبل ما المتصفح يفتح
const CEREBRO_MAX = 50, SEARCH_LOG = `${ROOT}/state/cerebro-searches.log`;
const takeSearch = async (what) => {
  const now = Math.floor(Date.now() / 1000), from = now - 86400;
  const old = await fs.readFile(SEARCH_LOG, "utf8").catch((e) => { if (e.code === "ENOENT") return ""; throw e; });
  const t = old.split("\n").map((l) => parseInt(l, 10)).filter((x) => x > from);
  if (t.length >= CEREBRO_MAX) rest(`${CEREBRO_MAX} Cerebro searches in the last 24 hours, the next at until=${t[t.length - CEREBRO_MAX] + 86400}`);
  await fs.appendFile(SEARCH_LOG, `${now} ${what}\n`);
};
// Helium رفض البحث نفسه (Not enough uses) ومابدأش: السطر بتاعه بيتشال
const giveBack = async (what) => {
  const l = (await fs.readFile(SEARCH_LOG, "utf8")).split("\n"), i = l.findLastIndex((x) => x.endsWith(" " + what));
  if (i >= 0) { l.splice(i, 1); await fs.writeFile(SEARCH_LOG, l.join("\n")); }
};
// لما رصيد Cerebro يخلص Helium بيرد 403 "Not enough uses." (rta-7017) ومابيكتبش حاجة على الصفحة (2026-12-15):
// بنراقب ردود الصفحة نفسها قبل الضغط على Get Keywords، وwindow.__amzNoUses بيبقى true
const watchUses = (page) => page.evaluate(() => {
  const hit = (t) => { if (/rta-7017|Not enough uses/.test(t)) window.__amzNoUses = true; };
  const f = window.fetch;
  window.fetch = async (...a) => { const r = await f(...a); r.clone().text().then(hit, () => {}); return r; };
  const send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function (...a) { this.addEventListener("loadend", () => hit(String(this.responseText))); return send.apply(this, a); };
});
// كذا حساب على نفس اللوجين ("accounts": [{"id","name"}, ...] في helium.json، الأونر 2027-01-02): الـ 50 بيتوزعوا عليهم، الدور على اللي
// عليه بحثات أقل في آخر 24 ساعة. حساب Helium قال رصيده خلص بيرتاح ساعة والتاني يكمّل. الحد الكلي 50 زي ما هو
const SPENT = `${ROOT}/state/helium-spent.json`;
const spentUntil = async () => JSON.parse(await fs.readFile(SPENT, "utf8").catch(() => "{}"));
const heliumAccount = async () => {
  const sec = JSON.parse(await fs.readFile(`${ROOT}/.secrets/helium.json`, "utf8"));
  if (!sec.accounts?.length) return sec;
  const now = Math.floor(Date.now() / 1000), spent = await spentUntil();
  const log = (await fs.readFile(SEARCH_LOG, "utf8").catch(() => "")).split("\n").filter((l) => parseInt(l, 10) > now - 86400);
  const rank = (a) => [(spent[a.id] ?? 0) > now ? 1 : 0, log.filter((l) => l.endsWith(` acc=${a.id}`)).length];
  const [best] = sec.accounts.map((a) => [a, ...rank(a)]).sort((x, y) => x[1] - y[1] || x[2] - y[2]);
  return { ...sec, account_id: best[0].id, account_name: best[0].name };
};
const noUses = async (page, sec, what) => {
  if (!(await page.evaluate(() => window.__amzNoUses === true).catch(() => false))) return;
  if (what) await giveBack(what);
  const now = Math.floor(Date.now() / 1000), spent = { ...(await spentUntil()), [sec.account_id]: now + 3600 };
  await fs.writeFile(SPENT, JSON.stringify(spent));
  if (sec.accounts?.some((a) => (spent[a.id] ?? 0) <= now)) rest(`Cerebro uses of account ${sec.account_id} are spent, the other account is next until=${now + 60}`);
  rest("Helium's Cerebro uses are spent (403 Not enough uses)");
};

// space واحد ثابت لكل أداة: رقمه في state/<tool>.space، ويترجع بنفس نمط "Starting a reply"
async function openSpace(tool) {
  const file = `${ROOT}/state/${tool}.space`;
  const name = `amzhunter ${tool}`;
  let id = null;
  try { id = Number((await fs.readFile(file, "utf8")).trim()) || null; } catch {}
  const spaces = await listTaskSpaces();
  // الأرقام بتتعاد من 1 بعد restart لـ ego، فلازم الاسم كمان يطابق
  const entry = spaces.find((s) => s.id === id && s.name === name) ?? spaces.find((s) => s.name === name);
  const task = !entry
    ? await taskSpace(name)
    : entry.ownership === "user"
      ? await claimTaskSpace(entry.id)
      : entry.ownership === "agentDelegatedToUser"
        ? await takeOverTaskSpace(entry.id)
        : await taskSpace(entry.id);
  await fs.writeFile(file, String(task.spaceId));

  const pages = await task.pages();
  let page = pages[0];
  if (!page) {
    const tabs = await task.tabs();
    page = tabs.length ? await task.adopt(tabs[0].page) : await task.newPage();
  }
  // صفحة معلّقة (renderer واقف) مابترجعش لوحدها: 2026-12-27 البوت فضل 3 ساعات يرجع لنفس صفحة Helium الميتة، والصفحة الجديدة
  // كانت شغالة. الجديدة بتتفتح قبل ما القديمة تتقفل عشان الـ space مايفضاش
  const alive = await Promise.race([page.evaluate(() => 1).catch(() => 0), new Promise((ok) => setTimeout(ok, 20000, 0))]);
  if (!alive) {
    const dead = page;
    page = await task.newPage();
    await dead.close().catch(() => {});
  }
  for (const p of pages.slice(1)) await p.close().catch(() => {});
  // تابات زيادة فتحناها احنا قبل كده (popups) — تابات اليوزر مابنلمسهاش
  for (const t of await task.tabs()) {
    if (t.targetId === page.targetId || t.openedBy === "unknown" || t.openedBy === "user") continue;
    const p = t.label ? task.page(t.label) : await task.adopt(t.page).catch(() => null);
    await p?.close().catch(() => {});
  }
  return { task, page };
}

// استبيانات Helium وأمثالها ("Survey" dialog) بتقف قدام الزراير: بنقفلها قبل كل click/fill
async function closeSurveys(page) {
  await page.evaluate(() => {
    const re = /survey|feedback|how likely|quick question|we.d love/i;
    for (const d of document.querySelectorAll('[role=dialog], [aria-modal="true"], [class*="survey" i], [id*="survey" i]')) {
      const by = d.getAttribute("aria-labelledby");
      const label = (d.getAttribute("aria-label") || "") + " " + (by ? document.getElementById(by)?.innerText || "" : "") + " " + (d.innerText || "").slice(0, 400);
      if (!re.test(label)) continue;
      const b = [...d.querySelectorAll("button, [role=button], a")].find((x) =>
        /close|dismiss|no thanks|not now|skip|maybe later|^\s*[×✕x]\s*$/i.test((x.getAttribute("aria-label") || "") + " " + (x.innerText || "")));
      if (b) b.click(); else d.remove();
    }
  }).catch(() => {});
}

async function run(tool, body, space = tool) {
  let task;
  try {
    const args = JSON.parse(await fs.readFile(`${ROOT}/state/args-${tool}.json`, "utf8"));
    const s = await openSpace(space);
    task = s.task;
    for (const m of ["click", "fill"]) {
      const orig = s.page[m].bind(s.page);
      s.page[m] = async (...x) => { await closeSurveys(s.page); return orig(...x); };
    }
    const line = await body(s.page, task, args);
    await task.finish({ keep: [s.page.label] });
    console.log(line);
  } catch (e) {
    const line = e instanceof Done ? e.message : "ERROR: " + oneLine(e?.message ?? e);
    if (line.startsWith("HUMAN") && task) await task.handOff().catch(() => {});
    console.log(line);
  }
}

// نص الصفحة الظاهر (للبحث عن رسائل كابتشا / limit)
const bodyText = (page) => page.evaluate(() => document.body?.innerText ?? "");

// شارات الأرقام للموديل: مربع أحمر برقم أبيض فوق شمال كل عنصر مُعلَّم بـ data-amz-badge="<نص>" (أو attr تاني)
const drawBadges = (page, attr = "data-amz-badge") => page.evaluate((attr) => {
  document.querySelectorAll(".amz-badge").forEach((b) => b.remove());
  for (const el of document.querySelectorAll(`[${attr}]`)) {
    if (getComputedStyle(el).position === "static") el.style.position = "relative";
    const b = document.createElement("div");
    b.className = "amz-badge";
    b.textContent = el.getAttribute(attr);
    b.style.cssText = "position:absolute;top:4px;left:4px;z-index:2147483647;background:#e00000;color:#fff;font:bold 28px/1.1 Arial,Helvetica,sans-serif;padding:3px 10px;border-radius:6px;box-shadow:0 0 0 2px #fff;pointer-events:none;white-space:nowrap";
    el.appendChild(b);
  }
}, attr);

// viewport ثابت 1280 عشان 4-5 كروت في الصف تبقى مقروءة (بيتشال في shootBadged)
const VIEW = { width: 1280, height: 2000 }; // 3 صفوف كروت أمازون في اللقطة → 60 كارت في 6 لقطات
const setView = (page) => page.cdp("Emulation.setDeviceMetricsOverride", { ...VIEW, deviceScaleFactor: 1, mobile: false });

// سكرينشوتات للعناصر المُعلَّمة بالترتيب: كل لقطة بتبدأ من أول عنصر ماظهرش كامل في اللي قبلها
async function shootBadged(page, base, max) {
  const boxes = await page.evaluate(() => [...document.querySelectorAll("[data-amz-badge]")].map((e) => {
    const r = e.getBoundingClientRect();
    return [r.top + scrollY, r.bottom + scrollY];
  }));
  const dir = base.slice(0, base.lastIndexOf("/"));
  const name = base.slice(dir.length + 1);
  await fs.mkdir(dir, { recursive: true });
  for (const f of await fs.readdir(dir)) if (f.startsWith(name + "-") && /^-\d+\.png$/.test(f.slice(name.length))) await fs.rm(`${dir}/${f}`);
  const shots = [];
  let y = Math.max(0, Math.min(...boxes.map((b) => b[0])) - 10);
  while (boxes.length && shots.length < max) {
    await page.evaluate((top) => window.scrollTo(0, top), y);
    // الصور lazy: نجبر اللي في الشاشة تتحمّل ونستنى decode (لحد 6 ثواني) — من غيرها الكروت بتطلع فاضية
    await page.evaluate(() => Promise.race([
      Promise.all([...document.images].filter((i) => { const r = i.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight && r.width > 40; })
        .map((i) => { i.loading = "eager"; return i.decode().catch(() => {}); })),
      new Promise((ok) => setTimeout(ok, 6000)),
    ])).catch(() => {});
    await page.waitForTimeout(300);
    const file = `${base}-${shots.length + 1}.png`;
    await page.screenshot({ path: file });
    shots.push(file);
    const shownTo = (await page.evaluate(() => scrollY + innerHeight));
    const rest = boxes.filter((b) => b[1] > shownTo);
    if (!rest.length) break;
    const next = Math.min(...rest.map((b) => b[0])) - 10;
    y = next > y ? next : shownTo; // عنصر أطول من الشاشة: نكمل من آخر اللي اتصور
  }
  await page.cdp("Emulation.clearDeviceMetricsOverride").catch(() => {});
  return shots;
}

// ── صفحة تحقق من أمازون بدل النتايج ── الأداة بتقف وتطلب حد يكمّل (HUMAN)، إلا لو التسطيبة فيها hook
// (config/hooks/browser.js) بيعرّف onAmazonCheck(page, type, n, go) ويرجّع true لو الصفحة تتشاف تاني.
// text / button / other = أنواع صفحة التحقق ؛ error = صفحة "Sorry! Something went wrong" بدل النتايج
const CHECK_PNG = `${ROOT}/state/amazon-check.png`;
const amazonCheckPage = (page) => page.evaluate(() => {
  if (document.querySelector('#captchacharacters, form[action*="validateCaptcha"] input[type=text]')) return "text";
  if (/\/checkpoint\//.test(location.pathname) || document.querySelector('#checkpointForm, #continueCheck, form[action*="validateCaptcha"]')) return "button";
  if (/robot check|captcha/i.test(document.title) || document.querySelector('#captcha-container, iframe[src*="captcha" i]')) return "other";
  if (/sorry! something went wrong|service unavailable/i.test(document.title + " " + (document.body?.innerText || "").slice(0, 600))
    && !document.querySelector('[data-component-type="s-search-result"]')) return "error";
  return null;
}).catch(() => null);
async function saveCheckShot(page) {
  await page.evaluate(() => window.scrollTo(0, 0)).catch(() => {});
  await page.screenshot({ path: CHECK_PNG });
  return CHECK_PNG;
}

// ── شاشة السكريبت مش متوقعها (الأونر 2026-12-10: "بعض الخطوات لازم يبقا فيها عقل وماينفعش تبقا اسكريبت فقط") ──
// متصفح جديد أو Helium/أمازون غيّروا حاجة: شباك ترحيب، جولة، إعلان، كوكيز، سؤال. السكريبت مايقدرش يخمّن، فالأزرار
// الظاهرة بتاخد أرقام على سكرينشوت، وموديل (SCREEN وإلا VISION1 في config/models.env، tools/screen-ask.sh) بيختار خطوة
// واحدة: يدوس رقم، أو Escape، أو يستنى، أو "تم"، أو "محتاج حد" (HUMAN). الموديل مابيكتبش في أي خانة (لا باسوورد ولا
// كود) ومابيحلّش كابتشا. true = عمل حاجة، فالخطوة تتجرّب تاني (اتجرّب 2026-12-10: Skip في شباك ترحيب، HUMAN في لوجين).
async function unstick(page, goal) {
  const { execFile } = await import("node:child_process");
  const png = `${ROOT}/state/unstick.png`, prompt = `${ROOT}/state/unstick.prompt`;
  const items = await page.evaluate(() => {
    document.querySelectorAll("[data-amz-n]").forEach((e) => e.removeAttribute("data-amz-n"));
    const out = [];
    for (const el of document.querySelectorAll('button, a[href], [role=button], [role=link], [role=tab], [role=menuitem], [role=checkbox], input[type=submit], input[type=button], [aria-label*="close" i]')) {
      const r = el.getBoundingClientRect();
      if (out.length >= 60 || !r.width || !r.height || r.bottom < 0 || r.top > innerHeight || getComputedStyle(el).visibility === "hidden") continue;
      el.setAttribute("data-amz-n", String(out.length + 1));
      out.push((el.innerText || el.value || el.getAttribute("aria-label") || el.title || "").trim().replace(/\s+/g, " ").slice(0, 60));
    }
    return out;
  }).catch(() => []);
  await drawBadges(page, "data-amz-n").catch(() => {});
  await fs.rm(png, { force: true });
  const shot = await page.screenshot({ path: png }).then(() => true, () => false);
  await page.evaluate(() => document.querySelectorAll(".amz-badge").forEach((b) => b.remove())).catch(() => {});
  if (!shot) return false;   // من غير صورة الموديل بيخمّن من النص بس (2026-12-10: داس نفس اللينك 3 مرات)
  await fs.writeFile(prompt, (await fs.readFile(`${ROOT}/prompts/unstick.md`, "utf8")) +
    `\nGOAL: ${goal}\nURL: ${await page.url()}\nELEMENTS:\n` + items.map((t, k) => `${k + 1} ${t || "(no text)"}`).join("\n") + "\n");
  const reply = await new Promise((ok) => execFile(`${ROOT}/tools/screen-ask.sh`, [prompt, png], { timeout: 600000 },
    (e, out) => ok(e ? "" : out)));
  let a;
  try { a = JSON.parse(reply.slice(reply.indexOf("{"), reply.lastIndexOf("}") + 1)); } catch { return false; }   // مفيش موديل: غلط السكريبت يفضل
  await fs.appendFile(`${ROOT}/state/unstick.log`, `${new Date().toISOString()} ${goal} | ${oneLine(a.what)} -> ${a.action}${a.n ? " " + a.n + " " + items[a.n - 1] : ""}\n`);
  if (a.action === "human") human(`${oneLine(a.why || a.what)} (${goal}): finish it by hand in the bot browser (tools/browser-window.sh off the Mac), then rerun png=${png}`);
  if (a.action === "click" && items[a.n - 1] !== undefined) await page.click(`[data-amz-n="${a.n}"]`, { label: "unstick: " + items[a.n - 1] }).catch(() => {});
  else if (a.action === "close") await page.press("body", "Escape").catch(() => {});
  else if (a.action === "wait") await page.waitForTimeout(5000);
  else return false;   // done (الصفحة شكلها تمام والسكريبت هو اللي مش لاقي) أو رد مش مفهوم
  await page.waitForTimeout(2000);
  return true;
}

// step()، ولو فشلت: الموديل يشيل اللي قدامها ويتجرّب تاني (لحد 3 مرات)؛ HUMAN بيعدّي زي ما هو
async function withHelp(page, goal, step, times = 3) {
  for (let i = 0; ; i++) {
    try { return await step(); } catch (e) {
      if ((e instanceof Done && /^(HUMAN|WAIT)/.test(e.message)) || i >= times || !(await unstick(page, goal))) throw e;
    }
  }
}

// صفحة Cerebro على حساب البوت. Helium ساعات بيحوّلها بعد ثواني لداشبورد الحساب الـ Free (اللوجين فرعي)، والأداة كانت بتستنى خانة
// البحث هناك لحد ما الكلمة تفشل 3 مرات (2026-12-22). فتح الداشبورد بالـ accountId بيرجّع الحساب، وبعدها Cerebro تاني (لحد 3 مرات)
async function openCerebro(page, acc, box, H = "https://members.helium10.com") {
  for (let i = 1; ; i++) {
    await page.goto(`${H}/cerebro?accountId=${acc}`, { timeout: 60000 });
    if (new URL(await page.url()).pathname.startsWith("/user/")) fail("Helium 10 is logged out right after helium-ensure");
    const moved = () => page.evaluate((a) => !/cerebro/.test(location.pathname) || new URLSearchParams(location.search).get("accountId") !== a, String(acc)).catch(() => false);
    for (let t = 0; t < 20 && !(await moved()); t++) {
      if (await page.evaluate((s) => !!document.querySelector(s), box).catch(() => false)) return;
      await page.waitForTimeout(1000);
    }
    if (!(await moved())) return;   // صفحة Cerebro نفسها بس الخانة مش باينة: withHelp بتاع الأداة يتصرف
    const at = new URL(await page.url());
    // مفيش بحث حصل: الكلمة ترجع الطابور وتستنى ربع ساعة من غير ما تتحسب فشل (2026-12-25: 7 كلمات اتشالت كده في يومين)
    if (i === 3) rest(`Helium 10 keeps leaving Cerebro for ${at.pathname} of account ${at.searchParams.get("accountId")}, expected ${acc} until=${Math.floor(Date.now() / 1000) + 900}`);
    await page.goto(`${H}/dashboard?accountId=${acc}`, { timeout: 60000 });
    await page.waitForTimeout(3000);
  }
}

// جدول Cerebro للصفحة اللي بعدها. البحث اتعمل واتحسب خلاص، فلو الصفحة ماتحركتش موديل يشوف الشاشة ويحلها بدل ما الكلمة
// ترجع الطابور ويتعمل لها بحث جديد (2026-12-16: كلمة وقفت عند صفحة 5 واتبحثت مرتين). first = أول كلمة في الصفحة دي
async function nextPage(page, first, pg) {
  const moved = (f) => { const c = document.querySelector('[data-testid="table-row"] [data-testid="table-cell-phrase"]');
    return !!c && c.innerText.replace(/\s+/g, " ").trim() !== f; };
  await withHelp(page, `Cerebro's keyword table showing page ${pg + 1} (the table's "Next page" arrow, nothing over the table)`, async () => {
    if (!(await page.evaluate(moved, first)))   // الموديل ممكن يكون قلب الصفحة بنفسه
      await page.click('[data-testid="table-pagination"] a[aria-label="Next page"] >> nth=-1', { label: "next page" });
    // 60 s: a slow page is waited for here, not by a model looking at loading placeholders (2026-12-17)
    await page.waitForFunction(moved, first, { timeout: 60000 }).catch(() => fail(`Cerebro table did not move to page ${pg + 1}`));
  });
}
