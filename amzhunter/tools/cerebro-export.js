// cerebro-export.js — Cerebro (Amazon US) لكلمة بذرة → فلاتر Cerebro نفسها → قراية الجدول صفحة صفحة → CSV
// (من غير Export Data: قرار الأونر)
// الأونر (2026-12-15): 50 بحث في اليوم بس، فكل بحث بيتقري كله: كل كلمة ليها أي سيرش فوليوم بتتحفظ برقمها
// (amzdb.py بيطبّق أرقام الفلترة، والصفوف دي نفسها مصدر أسامي المنتج التانية بدل بحث مخصوص). filters/pages اختياري
await run("cerebro-export", async (page, task, { keyword, out, filters, pages = 200 }) => {
  const sec = JSON.parse(await fs.readFile(`${ROOT}/.secrets/helium.json`, "utf8"));
  const inp = 'input[placeholder^="Enter a keyword"]';
  const FILTERS = filters || [["Search Volume|Min", "1"]];
  // عمود الـ CSV ← data-testid بتاع الخلية في جدول Cerebro
  const COLS = [["Keyword Phrase", "phrase"], ["Search Volume", "impressionExact30"], ["Title Density", "exactTitleMatchProductsCount"],
    ["Keyword Sales", "monthlySales"], ["CPR", "newCprExact"], ["Competing Products", "resultsNumber"], ["Cerebro IQ Score", "iq"]];
  const visibleMsg = () => page.evaluate(() =>
    [...document.querySelectorAll('[role=dialog], [role=alert], [class*="toast" i], [class*="notification" i], [class*="modal" i]')]
      .filter((e) => e.offsetParent).map((e) => e.innerText.trim()).filter(Boolean).join(" | "));
  const filtered = () => page.evaluate(() => document.body.innerText.match(/([\d,]+) Filtered Keywords/)?.[1] ?? "");
  const rowCount = () => page.evaluate(() => document.querySelectorAll('[data-testid="table-row"]').length);

  await page.goto(`https://members.helium10.com/cerebro?accountId=${sec.account_id}`, { timeout: 60000 });
  if (new URL(await page.url()).pathname.startsWith("/user/")) fail("Helium 10 is logged out right after helium-ensure");
  await withHelp(page, "Cerebro's keyword search box, nothing over it", () => page.waitForSelector(inp, { timeout: 20000 }));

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

  // الكلمة: Enter بيحوّلها tag وبعدها زرار Get Keywords بيتفعّل
  await page.fill(inp, keyword);
  await page.press(inp, "Enter");
  await page.waitForFunction(() => !document.querySelector('[data-testid="getkeywords"]')?.disabled, undefined, { timeout: 10000 });
  await watchUses(page);
  await page.click('[data-testid="getkeywords"]', { label: "get keywords" });
  // كلمة اتبحثت قبل كده → "You've searched this product before": نعمل بحث جديد (داتا النهارده مش التاريخ)
  await withHelp(page, "Cerebro running the keyword search: its results table, or a 'Run New Search' button", () => page.waitForFunction(() => window.__amzNoUses || /\/find-by-keyword\//.test(location.pathname) || [...document.querySelectorAll("button")].some((b) => b.innerText.trim() === "Run New Search"), undefined, { timeout: 60000 })
    .then(() => noUses(page))
    .catch(async (e) => { if (e instanceof Done) throw e; fail("Cerebro did not start the search: " + (oneLine(await visibleMsg()) || oneLine((await bodyText(page)).slice(0, 300)))); }));
  if (!/\/find-by-keyword\//.test(await page.url())) await page.click('text="Run New Search"', { label: "run new search" });
  await searched("keyword " + keyword);
  await page.waitForFunction(() => window.__amzNoUses || /\/find-by-keyword\//.test(location.pathname) && /Total Keywords\s*[\d,]+/.test(document.body.innerText) && document.querySelector('[data-testid="table-row"]'), undefined, { timeout: 180000 })
    .catch(async () => fail("Cerebro gave no results: " + (oneLine(await visibleMsg()) || oneLine((await bodyText(page)).slice(0, 300)))));
  await noUses(page);
  const total = (await page.evaluate(() => document.body.innerText.match(/Total Keywords\s*([\d,]+)/)[1])).replace(/,/g, "");

  // الفلاتر: كل خانة Min/Max بنعلّمها باسم الفلتر اللي فوقها؛ الفلتر اللي مش موجود بيتساب (amzdb.py بيراجع الأرقام)
  // بروفايل جديد (2026-12-10، Chromium): اللوحة مش ظاهرة ومفيش "Show Filters" بنفس الشكل؛ الموديل يفتحها أو يقفل اللي فوقها
  await withHelp(page, "Cerebro's filters panel open, with the Min and Max boxes of the filters (Search Volume, Title Density...) visible", async () => {
    if (await page.evaluate(() => [...document.querySelectorAll("*")].some((e) => e.children.length === 0 && e.textContent.trim() === "Show Filters")))
      await page.click('text="Show Filters"', { label: "show filters" });
    await page.waitForSelector('input[placeholder="Min"]', { state: "visible", timeout: 15000 });
  });
  const marked = await page.evaluate(() => {
    const out = [];
    for (const i of document.querySelectorAll('input[placeholder="Min"], input[placeholder="Max"]')) {
      if (!i.offsetParent) continue;
      let p = i, label = "";
      for (let k = 0; k < 6 && p && !label; k++, p = p.parentElement) label = p.innerText?.replace(/\s+/g, " ").trim() ?? "";
      i.setAttribute("data-amz-f", label + "|" + i.placeholder);
      out.push(label + "|" + i.placeholder);
    }
    return out;
  });
  const before = await filtered();
  for (const [k, v] of FILTERS) if (marked.includes(k)) await page.fill(`[data-amz-f="${k}"]`, v);
  await page.click('[data-testid="applyfilters"]', { label: "apply filters" });
  await page.waitForFunction((b) => { const m = document.body.innerText.match(/([\d,]+) Filtered Keywords/); return m && m[1] !== b; }, before, { timeout: 60000 }).catch(() => {});
  await page.waitForTimeout(1500);
  const want = Number((await filtered()).replace(/,/g, "")) || 0;

  // أكبر عدد صفوف في الصفحة (فيه نسختين من القايمة؛ الحقيقية هي اللي تحت الجدول)
  if (want > (await rowCount())) {
    await page.click('[data-testid="table-rows-per-page"] div[data-open][tabindex] >> nth=-1', { label: "open rows per page" });
    await page.waitForSelector("[role=option]", { timeout: 10000 });
    await page.evaluate(() => [...document.querySelectorAll("[role=option]")].filter((o) => o.offsetParent && /^\d+$/.test(o.innerText.trim()))
      .sort((a, b) => +b.innerText - +a.innerText)[0]?.setAttribute("data-amz-rpp", "1"));
    await page.click("[data-amz-rpp]", { label: "largest rows per page" });
    await page.waitForFunction((w) => document.querySelectorAll('[data-testid="table-row"]').length >= Math.min(w, 100), want, { timeout: 30000 }).catch(() => {});
  }

  // قراية كل الصفحات
  const rows = [];
  for (let pg = 1; pg <= pages; pg++) {
    const start = rows.length;
    rows.push(...(await page.evaluate((cols) => [...document.querySelectorAll('[data-testid="table-row"]')].map((r) =>
      cols.map(([, id]) => r.querySelector(`[data-testid="table-cell-${id}"]`)?.innerText.replace(/\s+/g, " ").trim() ?? "")), COLS)));
    const next = await page.evaluate(() => [...document.querySelectorAll('[data-testid="table-pagination"] a[aria-label="Next page"]')].pop()?.getAttribute("aria-disabled"));
    if (next !== "false" || want === 0) break;
    const first = rows[start]?.[0];
    await page.click('[data-testid="table-pagination"] a[aria-label="Next page"] >> nth=-1', { label: "next page" });
    await page.waitForFunction((f) => { const c = document.querySelector('[data-testid="table-row"] [data-testid="table-cell-phrase"]'); return c && c.innerText.replace(/\s+/g, " ").trim() !== f; }, first, { timeout: 30000 })
      .catch(() => fail(`Cerebro table did not move to page ${pg + 1}`));
  }

  const q = (s) => `"${String(s).replace(/"/g, '""')}"`;
  const csv = [COLS.map(([h]) => h).join(","), ...rows.map((r) => r.map(q).join(","))].join("\n") + "\n";
  await fs.mkdir(`${ROOT}/exports`, { recursive: true });
  await fs.writeFile(out, csv);
  return `TOTAL ${total}\nCSV ${out} rows=${rows.length}`;
});
