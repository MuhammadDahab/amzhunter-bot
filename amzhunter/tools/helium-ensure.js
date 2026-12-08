// helium-ensure.js — مسجّل دخول على Helium 10 وعلى الحساب المطلوب (account_name / account_id من .secrets/helium.json)
// الحساب في Helium بيتحدد من ?accountId= في الـ URL (قايمة Switch Accounts نفسها لينكات dashboard?accountId=)
await run("helium-ensure", async (page, task) => {
  const sec = JSON.parse(await fs.readFile(`${ROOT}/.secrets/helium.json`, "utf8"));
  const H = "https://members.helium10.com";
  const ID = sec.account_id, HOME = `${H}/dashboard?accountId=${ID}`;
  const path = async () => new URL(await page.url()).pathname;
  const urlAccount = async () => new URL(await page.url()).searchParams.get("accountId");
  const SPACE = 'the ego lite space "amzhunter helium-ensure"';
  const tickRemember = () => page.evaluate(() => { const c = document.querySelector("input[type=checkbox]"); if (c && !c.checked) c.click(); });

  // آخر إيميل Helium (كود / رابط موافقة) بعد after، من webhook اختياري (.secrets/n8n.json)؛ من غيره = HUMAN — كل 10 ثواني لحد 4 دقايق
  async function mailFromHelium(after) {
    const n8n = JSON.parse(await fs.readFile(`${ROOT}/.secrets/n8n.json`, "utf8").catch(() => "null"));
    if (!n8n) human(`Helium 10 sent an email code/approval link: finish the login by hand in ${SPACE}, then rerun`);
    const q = new URLSearchParams({ to: sec.email, after: String(after) });
    let why = "nothing arrived";
    for (let t = 0; t < 240000; t += 10000) {
      try {
        const r = await fetch(`${n8n.url}?${q}`, { headers: { [n8n.header]: n8n.key }, signal: AbortSignal.timeout(15000) });
        const d = await r.json();
        if (d.found && Date.parse(d.date) / 1000 >= after && (d.code || d.approve_link)) return d;
      } catch (e) {
        // EHOSTUNREACH = ego lite مالوش إذن Local Network في macOS
        why = e.cause?.code === "EHOSTUNREACH" ? "n8n unreachable: allow ego lite in System Settings > Privacy & Security > Local Network" : "n8n error " + (e.cause?.code || e.message);
      }
      await new Promise((ok) => setTimeout(ok, 10000));
    }
    human(`no Helium 10 email code/approval in 4 min (${why}): finish the login by hand in ${SPACE}, then rerun`);
  }

  // المسار السريع: الصفحة المحفوظة على نفس الحساب والـ API بيرد → مفيش تنقّل
  const plan = async () => {
    const r = await page.fetch(`/api/v1/customers/subscription/current-data?accountId=${ID}`, { timeout: 15000 }).catch(() => null);
    try { return JSON.parse(r.body).data.plan.title; } catch { return null; }
  };
  const fast = (await page.url()).startsWith(H) && (await urlAccount()) === ID && (await plan());
  if (!fast) await page.goto(HOME, { timeout: 60000 });

  // تسجيل الدخول
  let sentAfter = null;
  if ((await path()).startsWith("/user/code-required")) {
    await page.goto(`${H}/user/signin`, { timeout: 60000 }); // صفحة كود قديمة: نبدأ من الأول عشان كود جديد
    if ((await path()).startsWith("/user/code-required")) sentAfter = Math.floor(Date.now() / 1000) - 600;
  }
  if ((await path()).startsWith("/user/signin")) {
    await page.fill('input[name="LoginForm[email]"]', sec.email);
    await page.fill('input[name="LoginForm[password]"]', sec.password);
    await tickRemember();
    sentAfter = Math.floor(Date.now() / 1000) - 30; // سماحية لفرق الساعة بين سيرفر الإيميل والماك
    await page.click('loc=role:button[name="LOG IN"]', { label: "log in to Helium 10" });
    await page.waitForURL((u) => !String(u).includes("/user/signin"), { timeout: 30000 }).catch(() => {});
    if ((await path()).startsWith("/user/signin")) {
      const msg = await page.evaluate(() => [...document.querySelectorAll(".help-block, .alert, [class*=error]")].map((e) => e.innerText.trim()).filter(Boolean).join(" | "));
      human(`Helium 10 login did not go through (${oneLine(msg) || "CAPTCHA or unknown"}): log in by hand in ${SPACE}, then rerun`);
    }
  }
  // تحقق بالإيميل: كود (code-required) أو رابط موافقة ("Suspicious activity")
  if (sentAfter && (await path()).startsWith("/user/")) {
    const mail = await mailFromHelium(sentAfter);
    const codeBox = 'input[name*="verificationCode"]';
    if (mail.code && (await page.evaluate((s) => !!document.querySelector(s), codeBox))) {
      await page.fill(codeBox, mail.code);
      await tickRemember();
      await page.click('loc=role:button[name="LOG IN"]', { label: "submit Helium email code" });
      await page.waitForURL((u) => !String(u).includes("/user/code-required"), { timeout: 30000 }).catch(() => {});
    } else if (mail.approve_link) {
      const p2 = await task.newPage();
      await p2.goto(mail.approve_link, { timeout: 60000 });
      await p2.waitForTimeout(3000);
      await p2.close();
      await page.goto(HOME, { timeout: 60000 });
    }
  }
  if ((await path()).startsWith("/user/"))
    human(`Helium 10 stopped on ${await path()} ("${oneLine(await page.title())}"): finish that step by hand in ${SPACE}, then rerun`);

  // تبديل الحساب = فتح الـ dashboard بالـ accountId المطلوب (بعد اللوجين بيرجع على FreeAcc)
  if ((await urlAccount()) !== ID) await page.goto(HOME, { timeout: 60000 });

  // التأكد: اسم الحساب في قايمة اليوزر (data-testid ثابتة) + accountId في الـ URL
  await page.waitForSelector('[data-testid="header-user-btn"]', { timeout: 30000 });
  if (!(await page.evaluate(() => !!document.querySelector('[data-testid="header-user-dropdown"]'))))
    await page.click('[data-testid="header-user-btn"]', { label: "open Helium account menu" });
  await page.waitForSelector('[data-testid="header-user-switch-accounts-btn"]', { timeout: 15000 });
  const name = await page.evaluate(() => document.querySelector('[data-testid="header-user-switch-accounts-btn"]').previousElementSibling?.innerText.trim() ?? "");
  await page.click('[data-testid="header-user-btn"]', { label: "close Helium account menu" }).catch(() => {});
  const id = await urlAccount();
  if (name !== sec.account_name || id !== ID) fail(`active Helium account is "${name}" id=${id}, expected "${sec.account_name}" id=${ID}`);
  return `OK account=${name} id=${id}`;
});
