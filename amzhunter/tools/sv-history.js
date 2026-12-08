// sv-history.js — تاريخ السيرش فوليوم لكل كلمة (نفس داتا أيقونة الشارت جنب Search Volume في Cerebro)
// GET h10api.pacvue.com/rta/keywords-api/search-volume/chart?keyword= → results.history أسبوعي [{timestamp, exact}] (~3 سنين)
// كل نقطة = سيرش فوليوم آخر 30 يوم يوم النقطة (آخر نقطة = عمود Search Volume)، فالشهر = متوسط نقطه
// مفيش batch: request لكل كلمة. الكلمة لازم lowercase زي Cerebro بالظبط؛ كلمة مش عندهم = 400 "No Phrase ID!" → []
await run("sv-history", async (page, task, { phrases, out }) => {
  const sec = JSON.parse(await fs.readFile(`${ROOT}/.secrets/helium.json`, "utf8"));
  const acc = sec.account_id;

  // h10api عايز x-pacvue-token (JWT بيعيش ~24 ساعة) من localStorage، وتطبيق Helium هو اللي بيجدده: نفتح صفحة Helium ونستنى توكن صالح
  // صفحة Helium ساعات بتعمل redirect لنفسها بعد ما تفتح ("Inspected target navigated or closed"، مرتين 2026-12-07):
  // أي خطوة على الصفحة بتستنى تهدى وتتعاد لحد 4 مرات
  const steady = async (step) => {
    for (let i = 0; ; i++) {
      try { return await step(); } catch (e) {
        if (i >= 3 || !/navigated or closed|context was destroyed|detached/i.test(e?.message ?? "")) throw e;
        await page.waitForLoadState("domcontentloaded").catch(() => {});
        await page.waitForTimeout(3000);
      }
    }
  };
  // الطلبات بتطلع من صفحة ثابتة على نفس الدومين (favicon.ico): صفحة Cerebro تطبيق بيتنقّل لوحده وسط الشغل
  // ("navigated or closed" وCORS لما بيروح دومين تاني، 2026-12-07). localStorage واحد للدومين كله، فالتوكن موجود هناك.
  // صفحة Cerebro بتتفتح بس لما التوكن يقرّب يخلص، علشان التطبيق يجدده.
  const still = "https://members.helium10.com/favicon.ico";
  const valid = (acc) => { try {
    const t = JSON.parse(localStorage.getItem("PACVUE_TOKENS"))[acc].pacvueToken;
    return JSON.parse(atob(t.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).exp * 1000 > Date.now() + 120000 ? t : null;
  } catch { return null; } };
  await steady(() => page.goto(still, { timeout: 60000 }));
  let token = await steady(() => page.evaluate(valid, acc));
  if (!token) {
    await steady(() => page.goto(`https://members.helium10.com/cerebro?accountId=${acc}`, { timeout: 60000 }));
    if (new URL(await steady(() => page.url())).pathname.startsWith("/user/")) fail("Helium 10 is logged out right after helium-ensure");
  const fresh = (acc) => { try {
    const t = JSON.parse(localStorage.getItem("PACVUE_TOKENS"))[acc].pacvueToken;
    return JSON.parse(atob(t.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).exp * 1000 > Date.now() + 120000;
  } catch { return false; } };
    await steady(() => page.waitForFunction(fresh, acc, { timeout: 30000 }))
      .catch((e) => fail("no valid Helium API token (PACVUE_TOKENS) in the page: " + oneLine(e?.message)));
    await steady(() => page.goto(still, { timeout: 60000 }));
    token = await steady(() => page.evaluate(valid, acc));
    if (!token) fail("the Helium API token was not renewed");
  }

  const res = {};
  let n = 0, limited = 0;
  for (const [i, p] of phrases.entries()) {
    // 1.5-3 ث بين كل شارت: Helium بيرد 429 لو الطلبات أسرع من كده
    if (i) await page.waitForTimeout(1500 + Math.floor(Math.random() * 1500));
    const kw = String(p).trim().toLowerCase();
    const r = await steady(() => page.fetch(`https://h10api.pacvue.com/rta/keywords-api/search-volume/chart?accountId=${acc}&keyword=${encodeURIComponent(kw)}&marketplace=ATVPDKIKX0DER&moduleId=keywordresearch`,
      { headers: { Accept: "application/json", "x-pacvue-token": "Bearer " + token }, timeout: 30000 }));
    if (r.status === 400 && /No Phrase ID/.test(r.body)) { res[p] = []; continue; }
    // كتير على Helium: نحفظ اللي اتقرا، والـ step script بيريّح الشارت (limited=ثواني، retry-after لو موجود وإلا نص ساعة)
    if (r.status === 429) { limited = Number(r.headers?.["retry-after"]) || 1800; break; }
    if (r.status !== 200) fail(`search-volume chart ${r.status} for "${kw}": ${oneLine(r.body)}`);
    const months = {};
    for (const { timestamp, exact } of JSON.parse(r.body).results.history) (months[new Date(timestamp * 1000).toISOString().slice(0, 7)] ??= []).push(exact);
    res[p] = Object.entries(months).map(([month, v]) => ({ month, sv: Math.round(v.reduce((a, b) => a + b, 0) / v.length) }));
    n++;
  }
  await fs.mkdir(`${ROOT}/exports`, { recursive: true });
  await fs.writeFile(out, JSON.stringify(res));
  return `OK ${out} n=${n}` + (limited ? ` limited=${limited}` : "");
});
