#!/bin/bash
# test of the Chromium backend (tools/chromium.mjs) and the screen fallback (withHelp/unstick in common.js) on local pages:
# no internet, no real model (a stub answers "click Skip"). Needs Playwright: ~/amzhunter/node_modules (INSTALL.md, step 2).
set -e
SRC=$PWD; NM=${AMZ_NODE_MODULES:-$HOME/amzhunter/node_modules}
[ -d "$NM/playwright" ] || { echo "SKIP: no Playwright in $NM"; exit 0; }
PW=$HOME/.cache/ms-playwright; [ "$(uname)" = Darwin ] && PW=$HOME/Library/Caches/ms-playwright
export PLAYWRIGHT_BROWSERS_PATH=${PLAYWRIGHT_BROWSERS_PATH:-$PW}
export HOME=$(mktemp -d) AMZ_BROWSER=chromium AMZ_CDP_PORT=$((20000 + RANDOM % 20000)); unset DISPLAY WAYLAND_DISPLAY
A=$HOME/amzhunter; mkdir -p $A/tools $A/state $A/prompts $HOME/www; ln -s "$NM" $A/node_modules
cp $SRC/tools/{_run.sh,common.js,chromium.mjs} $A/tools/; cp $SRC/prompts/unstick.md $A/prompts/
printf '#!/bin/bash\necho %s\n' "'{\"what\":\"welcome\",\"action\":\"click\",\"n\":2}'" > $A/tools/screen-ask.sh
chmod +x $A/tools/*.sh
port=$((20000 + RANDOM % 20000)); (cd $HOME/www && exec python3 -m http.server $port --bind 127.0.0.1 >/dev/null 2>&1) & srv=$!; disown $srv
trap 'kill $srv 2>/dev/null; pkill -f "remote-debugging-port=$AMZ_CDP_PORT" 2>/dev/null; rm -rf "$HOME"' EXIT
echo '<title>Start</title><form action="done.html"><input name="q"><button type="submit">LOG IN</button></form>' > $HOME/www/index.html
echo '<title>Done</title>' > $HOME/www/done.html; echo '{"ok":1}' > $HOME/www/api.json
echo '<style>#s{display:none}</style><input id="s"><div id="m"><button>Start tour</button><button onclick="m.remove();s.style.display=`block`">Skip</button></div>' > $HOME/www/welcome.html
cat > $A/tools/t-api.js <<EOF
await run("t-api", async (page) => {
  await page.goto("http://127.0.0.1:$port/index.html");
  await page.fill('input[name="q"]', "hi", { label: "q" });
  await page.click('loc=role:button[name="LOG IN"]', { label: "log in" });
  await page.waitForURL((u) => String(u).includes("done"), { timeout: 5000 });
  const r = await page.fetch("/api.json", { timeout: 5000 });
  await page.cdp("Emulation.clearDeviceMetricsOverride");
  return "OK " + new URL(await page.url()).search + " " + r.status + " " + r.body.trim();
});
EOF
cat > $A/tools/t-help.js <<EOF
await run("t-help", async (page) => {
  await page.goto("http://127.0.0.1:$port/welcome.html");
  await withHelp(page, "the search box", () => page.waitForSelector("#s", { state: "visible", timeout: 2000 }));
  return "OK helped";
});
EOF
# Helium moves Cerebro to the Free account's dashboard: openCerebro opens the bot's account again, then Cerebro (2026-12-22)
mkdir -p $HOME/www/cerebro $HOME/www/dashboard
echo '<script>if (localStorage.acc === "1") document.write("<input id=box>"); else setTimeout(() => location.href = "/dashboard/?accountId=2", 1500)</script>' > $HOME/www/cerebro/index.html
echo '<script>const a = new URLSearchParams(location.search).get("accountId"); if (a !== "2" && a !== "9") localStorage.acc = a</script>' > $HOME/www/dashboard/index.html
for a in 1 9; do echo "await run('t-acc$a', async (page) => { await openCerebro(page, '$a', '#box', 'http://127.0.0.1:$port'); return 'OK ' + new URL(await page.url()).search; });" > $A/tools/t-acc$a.js; done
cd $A/tools
[[ "$(bash _run.sh t-acc9 '{}')" == "WAIT: Helium 10 keeps leaving Cerebro for /dashboard/ of account 2, expected 9 until="* ]]
test "$(bash _run.sh t-acc1 '{}')" = 'OK ?accountId=1'
test "$(bash _run.sh t-api '{}')" = 'OK ?q=hi 200 {"ok":1}'
test "$(bash _run.sh t-api '{}')" = 'OK ?q=hi 200 {"ok":1}'                       # the same tab again, not a new one
test "$(curl -s localhost:$AMZ_CDP_PORT/json/list | grep -c '"type": "page"')" = 4   # one tab a tool (3) + the first blank one
test "$(bash _run.sh t-help '{}')" = "OK helped"; grep -q "GOAL: the search box" $A/state/unstick.prompt
grep -q "click 2 Skip" $A/state/unstick.log
echo CHROMIUM OK
