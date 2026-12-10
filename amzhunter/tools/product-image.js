// product-image.js — صور المنتج برّه أمازون (Bing Images → Google Images → eBay): أول ~12 نتيجة بأرقام + سكرينشوت
await run("product-image", async (page, task, { phrase, out }) => {
  const q = encodeURIComponent(phrase);
  const slug = out.slice(out.lastIndexOf("/") + 1).replace(/-web\.json$/, "");
  const N = 12;
  // كل محرك: URL، selector النتايج، فحص حيطة الكابتشا، واستخراج بيعلّم الكروت بـ data-amz-badge
  const ENGINES = [
    {
      name: "bing", url: `https://www.bing.com/images/search?q=${q}&form=HDRSC2&first=1`, ready: "a.iusc[m]",
      wall: () => /captcha|challenge/i.test(location.href) || /verify you are human|unusual traffic|solve the challenge/i.test(document.body?.innerText ?? ""),
      extract: (n) => [...document.querySelectorAll("a.iusc[m]")].filter((a) => a.offsetParent).slice(0, n).map((a, i) => {
        const m = JSON.parse(a.getAttribute("m") || "{}");
        (a.closest(".imgpt") || a.closest("li") || a).setAttribute("data-amz-badge", String(i + 1));
        return { n: i + 1, img: m.murl || m.turl || null, page: m.purl || null, title: (m.t || a.getAttribute("aria-label") || "").trim() };
      }),
    },
    {
      name: "google", url: `https://www.google.com/search?q=${q}&udm=2&hl=en`, ready: "div[data-lpage] img",
      wall: () => /\/sorry\/|consent\.google/.test(location.href) || !!document.querySelector("form#captcha-form"),
      extract: (n) => [...document.querySelectorAll("div[data-lpage]")].filter((d) => d.offsetParent && d.querySelector("img")).slice(0, n).map((d, i) => {
        const im = d.querySelector("img");
        d.setAttribute("data-amz-badge", String(i + 1));
        // الصورة الكبيرة مش في الـ DOM؛ بناخد الـ thumbnail لو URL حقيقي (مش data:)
        const img = [im.getAttribute("src"), im.dataset.src, im.dataset.iurl].find((u) => /^https?:/.test(u || "")) || null;
        return { n: i + 1, img, page: d.dataset.lpage || null, title: (im.alt || d.innerText || "").replace(/\s+/g, " ").trim().slice(0, 200) };
      }),
    },
    {
      name: "ebay", url: `https://www.ebay.com/sch/i.html?_nkw=${q}`, ready: 'li.s-item a[href*="/itm/"], li.s-card a[href*="/itm/"]',
      wall: () => /splashui|challenge/i.test(location.href) || /pardon our interruption|verify yourself/i.test(document.title + " " + (document.body?.innerText ?? "").slice(0, 500)),
      extract: (n) => [...document.querySelectorAll("li.s-item, li.s-card")].map((li) => ({
        li, a: li.querySelector('a[href*="/itm/"]'), im: li.querySelector("img"),
        title: (li.querySelector(".s-item__title, .s-card__title")?.innerText || "").replace(/\s+/g, " ").trim(),
      })).filter((x) => x.a && x.im && x.li.offsetParent && x.title && !/^shop on ebay$/i.test(x.title)).slice(0, n).map((x, i) => {
        x.li.setAttribute("data-amz-badge", String(i + 1));
        const src = [x.im.getAttribute("src"), x.im.dataset.src].find((u) => /^https?:/.test(u || "")) || null;
        return { n: i + 1, img: src && src.replace(/s-l\d+(\.\w+)$/, "s-l1600$1"), page: x.a.href.split("?")[0], title: x.title.replace(/^New Listing/i, "").trim() };
      }),
    },
  ];

  const tried = [], walls = [];
  for (const e of ENGINES) {
    // الشبكة ممكن تبقى بطيئة: نستنى النتايج نفسها مش تحميل الصفحة كلها
    await page.goto(e.url, { timeout: 90000, waitUntil: "commit" }).catch(() => {});
    if (e.name === "google") // حيطة الموافقة (consent) بتتعدّى بـ "Reject all"
      await page.evaluate(() => [...document.querySelectorAll("button")].find((b) => /^(reject all|accept all)$/i.test(b.innerText.trim()))?.click()).catch(() => {});
    const ok = await page.waitForSelector(e.ready, { timeout: 60000 }).then(() => true).catch(() => false);
    if (!ok) {
      const wall = await page.evaluate(e.wall).catch(() => false);
      if (wall) walls.push(e);
      tried.push(`${e.name}: ${wall ? "captcha/wall" : "no results"}`);
      continue;
    }
    await setView(page);
    await page.waitForTimeout(1000);
    const candidates = await page.evaluate(e.extract, N);
    if (!candidates.length) { tried.push(`${e.name}: 0 candidates`); continue; }
    await drawBadges(page);
    const shots = await shootBadged(page, `${ROOT}/images/${slug}-web`, 2);
    await fs.writeFile(out, JSON.stringify({ phrase, engine: e.name, candidates, shots }, null, 2));
    return `IMAGES ${out} candidates=${candidates.length} shots=${shots.length}`;
  }
  if (walls.length) {
    await page.goto(walls[0].url, { timeout: 90000, waitUntil: "commit" }).catch(() => {});
    human(`image search blocked (${tried.join("; ")}): solve the ${walls[0].name} check in the bot browser (space "amzhunter product-image"; tools/browser-window.sh off the Mac), then rerun`);
  }
  fail(`no product images found (${tried.join("; ")})`);
});
