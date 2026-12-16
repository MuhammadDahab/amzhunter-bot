// cerebro-asin.js — Cerebro reverse-ASIN (Amazon US) لحد 10 ASINs → فلتر Search Volume Min → ترتيب Search Volume تنازلي → أول max_rows صف → CSV
// نفس space الـ cerebro-export (والـ sh بياخد نفس القفل)
await run("cerebro-asin", async (page, task, { asins, out, min_sv = 100, max_rows = 200 }) => {
  const sec = JSON.parse(await fs.readFile(`${ROOT}/.secrets/helium.json`, "utf8"));
  const inp = 'input[placeholder^="Enter a keyword"]'; // نفس الخانة بتاخد كلمة أو لحد 10 ASINs
  // عمود الـ CSV ← data-testid بتاع الخلية؛ أول عمودين لازم، والباقي بيتساب لو الخلية مش موجودة
  const COLS = [["Keyword Phrase", "phrase"], ["Search Volume", "impressionExact30"], ["Cerebro IQ Score", "iq"],
    ["Competing Products", "resultsNumber"], ["Title Density", "exactTitleMatchProductsCount"]];
  const HDR = '[data-testid="table-header-impressionExact30"][data-field-name] div >> nth=0'; // فيه نسختين من الهيدر؛ الحقيقية عليها data-field-name
  const visibleMsg = () => page.evaluate(() =>
    [...document.querySelectorAll('[role=dialog], [role=alert], [class*="toast" i], [class*="notification" i], [class*="modal" i]')]
      .filter((e) => e.offsetParent).map((e) => e.innerText.trim()).filter(Boolean).join(" | "));
  const why = async () => `${new URL(await page.url()).pathname}: ` + (oneLine(await visibleMsg()) || oneLine((await bodyText(page)).slice(0, 300)));
  const filtered = () => page.evaluate(() => document.body.innerText.match(/([\d,]+) Filtered Keywords/)?.[1] ?? "");
  const rowCount = () => page.evaluate(() => document.querySelectorAll('[data-testid="table-row"]').length);
  const num = (s) => Number(String(s).replace(/[^\d]/g, "")) || 0;

  await page.goto(`https://members.helium10.com/cerebro?accountId=${sec.account_id}`, { timeout: 60000 });
  if (new URL(await page.url()).pathname.startsWith("/user/")) fail("Helium 10 is logged out right after helium-ensure");
  await withHelp(page, "Cerebro's product (ASIN) search box, nothing over it", () => page.waitForSelector(inp, { timeout: 20000 }).catch(async () => fail("Cerebro search box did not show: " + (await why()))));

  // السوق لازم Amazon US (العلم جوه زرار السوق جنب خانة البحث)
  const flag = () => page.evaluate(() => document.querySelector("#findKeywordSearch [data-open] img[alt]")?.alt);
  if ((await flag()) !== "United States") {
    await page.click("#findKeywordSearch [data-open][tabindex]", { label: "open marketplace list" });
    await page.waitForSelector("[role=option]", { timeout: 10000 });
    await page.evaluate(() => [...document.querySelectorAll("[role=option]")].find((o) => o.innerText.trim() === "www.amazon.com")?.setAttribute("data-amz-us", "1"));
    await page.click("[data-amz-us]", { label: "pick Amazon US" });
    await page.waitForTimeout(800);
    if ((await flag()) !== "United States") fail(`Cerebro marketplace is "${await flag()}", could not switch to Amazon US`);
  }

  // كل ASIN: كتابة + Enter → chip (بياخد ~0.7 ثانية). الـ placeholder بيختفي بعد أول chip فبنعلّم الخانة الأول
  await page.evaluate((s) => document.querySelector(s).setAttribute("data-amz-q", "1"), inp);
  for (const a of asins) {
    await page.fill("[data-amz-q]", a);
    await page.press("[data-amz-q]", "Enter");
    await page.waitForFunction((v) => !document.querySelector("[data-amz-q]").value && [...document.querySelectorAll('[data-chip="true"]')].some((c) => c.innerText.trim() === v), a, { timeout: 15000 })
      .catch(async () => fail(`Cerebro did not take ASIN ${a}: ${await why()}`));
  }
  await page.waitForFunction(() => !document.querySelector('[data-testid="getkeywords"]')?.disabled, undefined, { timeout: 10000 });
  await watchUses(page);
  await page.click('[data-testid="getkeywords"]', { label: "get keywords" });
  // نفس المنتجات اتبحثت قبل كده → "You've searched this product before": بحث جديد (داتا النهارده مش التاريخ)
  await page.waitForFunction(() => window.__amzNoUses || /\/find-by-product\//.test(location.pathname) || [...document.querySelectorAll("button")].some((b) => b.innerText.trim() === "Run New Search"), undefined, { timeout: 60000 })
    .catch(async () => fail("Cerebro did not start the search: " + (await why())));
  await noUses(page);
  if (!/\/find-by-product\//.test(await page.url())) await page.click('text="Run New Search"', { label: "run new search" });
  await searched("asin " + asins.join(","));
  await page.waitForFunction(() => window.__amzNoUses || /\/find-by-product\//.test(location.pathname) && /Total Keywords\s*[\d,]+/.test(document.body.innerText) && document.querySelector('[data-testid="table-row"]'), undefined, { timeout: 180000 })
    .catch(async () => fail("Cerebro gave no results: " + (await why())));
  await noUses(page);
  const total = (await page.evaluate(() => document.body.innerText.match(/Total Keywords\s*([\d,]+)/)[1])).replace(/,/g, "");

  // فلتر Search Volume Min بس (الفلاتر ظاهرة على طول في صفحة الـ ASIN)
  const before = await filtered();
  // بروفايل جديد (2026-12-10): اللوحة ممكن تبقى مقفولة زي صفحة الكلمة؛ الموديل يفتحها أو يقفل اللي فوقها
  await withHelp(page, "Cerebro's filters panel open, with the Search Volume Min box visible", () =>
    page.fill('[data-testid="searchvolume-min"] input', String(min_sv), { timeout: 15000 }));
  await page.click('[data-testid="applyfilters"]', { label: "apply filters" });
  await page.waitForFunction((b) => { const m = document.body.innerText.match(/([\d,]+) Filtered Keywords/); return m && m[1] !== b; }, before, { timeout: 30000 }).catch(() => {});
  await page.waitForTimeout(1500);
  const want = num(await filtered());

  // ترتيب Search Volume تنازلي: أول click تنازلي وتاني click تصاعدي؛ بنتأكد من الأرقام نفسها (الأيقونة مابتتغيرش)
  // لو الترتيب مانفعش بنقرا كل الصفوف ونرتّب احنا
  const isDesc = () => {
    const v = [...document.querySelectorAll('[data-testid="table-row"] [data-testid="table-cell-impressionExact30"]')].slice(0, 20)
      .map((c) => Number(c.innerText.replace(/[^\d]/g, "")) || 0);
    return v.length > 1 && v[0] > v[v.length - 1] && v.every((x, i) => !i || x <= v[i - 1]);
  };
  let sorted = false;
  for (let k = 0; k < 2 && !sorted && want > 1; k++) {
    await page.click(HDR, { label: "sort by search volume" });
    sorted = await page.waitForFunction(isDesc, undefined, { timeout: 15000 }).then(() => true, () => false);
  }
  const limit = sorted ? max_rows : Infinity;

  // أكبر عدد صفوف في الصفحة (فيه نسختين من القايمة؛ الحقيقية هي اللي تحت الجدول)
  if (Math.min(want, limit) > (await rowCount())) {
    await page.click('[data-testid="table-rows-per-page"] div[data-open][tabindex] >> nth=-1', { label: "open rows per page" });
    await page.waitForSelector("[role=option]", { timeout: 10000 });
    await page.evaluate(() => [...document.querySelectorAll("[role=option]")].filter((o) => o.offsetParent && /^\d+$/.test(o.innerText.trim()))
      .sort((a, b) => +b.innerText - +a.innerText)[0]?.setAttribute("data-amz-rpp", "1"));
    await page.click("[data-amz-rpp]", { label: "largest rows per page" });
    await page.waitForFunction((w) => document.querySelectorAll('[data-testid="table-row"]').length >= Math.min(w, 100), want, { timeout: 30000 }).catch(() => {});
  }

  // الأعمدة اللي ليها خلايا فعلاً
  const cols = await page.evaluate((cols) => {
    const r = document.querySelector('[data-testid="table-row"]');
    return cols.filter(([, id], i) => i < 2 || r?.querySelector(`[data-testid="table-cell-${id}"]`));
  }, COLS);

  // قراية الصفحات لحد max_rows (أو كلها لو الترتيب مانفعش)
  let rows = [];
  for (let pg = 1; pg <= 200 && rows.length < limit; pg++) {
    const start = rows.length;
    rows.push(...(await page.evaluate((cols) => [...document.querySelectorAll('[data-testid="table-row"]')].map((r) =>
      cols.map(([, id]) => r.querySelector(`[data-testid="table-cell-${id}"]`)?.innerText.replace(/\s+/g, " ").trim() ?? "")), cols)));
    const next = await page.evaluate(() => [...document.querySelectorAll('[data-testid="table-pagination"] a[aria-label="Next page"]')].pop()?.getAttribute("aria-disabled"));
    if (next !== "false" || want === 0 || rows.length >= limit) break;
    const first = rows[start]?.[0];
    await page.click('[data-testid="table-pagination"] a[aria-label="Next page"] >> nth=-1', { label: "next page" });
    await page.waitForFunction((f) => { const c = document.querySelector('[data-testid="table-row"] [data-testid="table-cell-phrase"]'); return c && c.innerText.replace(/\s+/g, " ").trim() !== f; }, first, { timeout: 30000 })
      .catch(() => fail(`Cerebro table did not move to page ${pg + 1}`));
  }
  rows = rows.sort((a, b) => num(b[1]) - num(a[1])).slice(0, max_rows);

  const q = (s) => `"${String(s).replace(/"/g, '""')}"`;
  const csv = [cols.map(([h]) => h).join(","), ...rows.map((r) => r.map(q).join(","))].join("\n") + "\n";
  await fs.mkdir(`${ROOT}/exports`, { recursive: true });
  await fs.writeFile(out, csv);
  return `TOTAL ${total}\nCSV ${out} rows=${rows.length}`;
}, "cerebro-export");
