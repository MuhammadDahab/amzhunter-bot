// amazon-serp.js — نتايج الصفحة الأولى على amazon.com بعنوان توصيل أمريكي
await run("amazon-serp", async (page, task, { phrase, out }) => {
  const searchUrl = "https://www.amazon.com/s?k=" + encodeURIComponent(phrase);
  let bot = 0; // كام صفحة تحقق ظهرت في الفحص ده (state/amazon-serp.log)
  const isUS = (t) => /\b\d{5}\b/.test(t); // أمريكا بتظهر "City 10001"؛ برّه بيظهر اسم الدولة
  const deliverTo = () => page.evaluate(() => (document.querySelector("#glow-ingress-line2")?.innerText ?? "").replace(/[\u200B-\u200F\uFEFF]/g, "").trim());

  const load = async (url) => {
    // The search cards are in the DOM; slow images and other resources can delay full load.
    const options = { timeout: 60000, waitUntil: "domcontentloaded" };
    // صفحة بطيئة بعد ما الـ navigation اتعمل commit مش غلط: الكروت بتتستنى تحت بـ waitForSelector
    const go = () => page.goto(url, options).catch((e) => { if (!/committed/.test(e.message)) throw e; });
    await go();
    if (!/^https:\/\/www\.amazon\.com\//.test(await page.url())) await go(); // redirect لأمازون تاني
    // صفحة تحقق بدل النتايج: الـ hook بتاع التسطيبة لو موجود، وإلا HUMAN (exit 2) والـ pipeline يستنى ربع ساعة
    for (let type, n = 0; (type = await amazonCheckPage(page)); n++) {
      bot++;
      if (!(typeof onAmazonCheck === "function" && (await onAmazonCheck(page, type, n, go))))
        human(`Amazon shows a check page (${type}): continue it by hand in the bot browser (space "amzhunter amazon-serp"; tools/browser-window.sh off the Mac), then rerun png=${await saveCheckShot(page)}`);
    }
    // بانر "روح لأمازون بلدك" / toaster التوصيل
    await page.evaluate(() => {
      const re = /^(stay on amazon\.com|dismiss|no thanks)$/i;
      for (const el of document.querySelectorAll("a, button, input[type=submit], span.a-button-text"))
        if (el.offsetParent && re.test((el.innerText || el.value || "").trim())) el.click();
    });
  };

  await load(searchUrl);
  let deliver;
  // الـ ZIP ممكن يتمسح (كوكيز جديدة)، فبنعيد ضبطه لحد مرتين
  for (let i = 0; !isUS(deliver = await deliverTo()); i++) {
    if (i === 2) fail(`deliver-to is still "${deliver}" after setting ZIP 10001`);
    // متصفح جديد: شباك كوكيز أو "روح لأمازون بلدك" أو إعلان ممكن يغطي اللينك؛ الموديل يشيله
    await withHelp(page, "the Amazon 'Deliver to' location box open, with its ZIP code input", async () => {
      if (!(await page.evaluate(() => !!document.querySelector("#GLUXZipUpdateInput")?.offsetParent)))
        await page.click("#nav-global-location-popover-link", { label: "open deliver-to popover", timeout: 15000 });
      await page.waitForSelector("#GLUXZipUpdateInput", { state: "visible", timeout: 15000 });
    });
    await page.fill("#GLUXZipUpdateInput", "10001");
    await page.click("#GLUXZipUpdate input", { label: "apply ZIP 10001" });
    await page.waitForSelector("#GLUXConfirmClose", { state: "visible", timeout: 8000 })
      .then(() => page.click("#GLUXConfirmClose", { label: "close location popover" }))
      .catch(() => {}); // أحيانًا الصفحة بتعمل reload لوحدها من غير زرار Continue
    await page.waitForTimeout(1500);
    await load(searchUrl);
  }

  await withHelp(page, "the Amazon search results list for the phrase", () => page.waitForSelector('[data-component-type="s-search-result"]', { timeout: 30000 })
    .catch(async () => fail("no search results: " + oneLine((await bodyText(page)).slice(0, 200)))));
  await setView(page);
  await page.waitForTimeout(800);

  const results = await page.evaluate(() => {
    const num = (s) => (s ? parseInt(s.replace(/[^\d]/g, ""), 10) || null : null);
    return [...document.querySelectorAll('.s-main-slot [data-component-type="s-search-result"][data-asin]')]
      .filter((c) => c.dataset.asin && !c.parentElement.closest('[data-component-type="s-search-result"], [class*="carousel"]'))
      .map((c, i) => {
        // أكبر صورة من srcset ("url 1x, url 2x" / "url 320w")
        const im = c.querySelector("img.s-image");
        const best = (im?.getAttribute("srcset") || "").split(",").map((x) => x.trim().split(/\s+/))
          .filter((x) => x[0]).map(([u, d]) => [u, parseFloat(d) || 1]).sort((a, b) => b[1] - a[1])[0]?.[0];
        // العنوان الجديد متقسم: h2 (الاسم) + span وصف جوه title-recipe — بنلزقهم
        const h2 = [...c.querySelectorAll("h2")].map((h) => (h.getAttribute("aria-label") || h.innerText).trim()).sort((a, b) => b.length - a.length)[0] ?? "";
        const more = [...c.querySelectorAll('[data-cy="title-recipe"] span[aria-label]')].filter((e) => !e.closest("h2")).map((e) => e.getAttribute("aria-label").trim()).filter((t) => !/sponsored information|ad feedback/i.test(t));
        // عدد التقييمات: aria-label "1,234 ratings"؛ احتياطي "(1.2K)" جوه reviews-block
        const ratings = [...c.querySelectorAll("a[aria-label]")].map((a) => a.getAttribute("aria-label")).find((l) => /^[\d,]+ ratings?$/.test(l));
        const paren = c.querySelector('[data-cy="reviews-block"]')?.innerText.match(/\(([\d.,]+)(K?)\)/i);
        const reviews = ratings ? num(ratings) : paren ? Math.round(parseFloat(paren[1].replace(/,/g, "")) * (paren[2] ? 1000 : 1)) : null;
        const sponsored = c.classList.contains("AdHolder") || !!c.querySelector(".puis-sponsored-label-text, [data-component-type='sp-sponsored-result']");
        c.setAttribute("data-amz-badge", sponsored ? `${i + 1} AD` : String(i + 1));
        return {
          pos: i + 1,
          asin: c.dataset.asin,
          title: [h2, ...more].filter(Boolean).join(" ").replace(/^Sponsored Ad - /, ""),
          sponsored,
          price: c.querySelector(".a-price:not([data-a-strike]) .a-offscreen")?.textContent.trim() || null,
          reviews,
          img: best || im?.src || null,
        };
      });
  });
  if (!results.length) fail("results page loaded but no product cards were found (selector change?)");

  // سكرينشوتات الصفحة الأولى بأرقام الكروت (للموديل اللي بيقرر بالصور) — serp/shots/<slug>-N.png
  // في الصور: الكروت بس — widgets/carousels بتتخفي عشان الـ 60 كارت يدخلوا في 6 لقطات
  await page.evaluate(() => { for (const el of document.querySelectorAll(".s-main-slot > *")) if (!el.matches("[data-amz-badge]") && !el.querySelector("[data-amz-badge]")) el.style.display = "none"; });
  await drawBadges(page);
  const slug = out.slice(out.lastIndexOf("/") + 1).replace(/\.json$/, "");
  const shots = await shootBadged(page, `${ROOT}/serp/shots/${slug}`, 6);

  const sponsored = results.filter((r) => r.sponsored).length;
  const data = { phrase, deliver_to: deliver, url: await page.url(), checked_at: new Date().toISOString(), results, shots };
  await fs.mkdir(`${ROOT}/serp`, { recursive: true });
  await fs.writeFile(out, JSON.stringify(data, null, 2));
  return `SERP ${out} organic=${results.length - sponsored} sponsored=${sponsored} deliver_to=${oneLine(deliver)} shots=${shots.length} bot=${bot}`;
});
