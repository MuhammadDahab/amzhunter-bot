#!/bin/bash
# doctor.sh [--telegram-test]: checks every part the bot needs, one line each: OK, or FAIL with the fix.
# Exit 1 on any FAIL. --telegram-test also posts one test line to the group. Takes a few minutes (browser + model calls).
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
A="$HOME/amzhunter"; P="$HOME/.hermes/profiles/amzhunter"
bad=0
ok() { echo "OK    $*"; }
no() { echo "FAIL  $*"; bad=1; }
val() { grep -s "^$2=" "$1" | tail -1 | cut -d= -f2- | tr -d "\"'"; }

# 1. programs
for c in hermes jq curl; do command -v $c >/dev/null && ok "$c" || no "$c is not installed (INSTALL.md, step 2)"; done
python3 -c 1 2>/dev/null && ok "python3" || no "python3 missing (INSTALL.md, step 2)"
if command -v ego-browser >/dev/null; then ok "browser: ego lite"   # the Mac; any other machine: Chromium through Playwright
else
  r=$(cd "$A" && node -e 'const p = require("playwright").chromium.executablePath(); require("fs").accessSync(p); console.log(p)' 2>&1) &&
    ok "browser: Chromium ($r)" || no "browser: no ego lite and no Chromium: cd ~/amzhunter && npm install playwright && npx playwright install --with-deps chromium"
fi

# 2. the files install.sh and the setup write
[ -f "$A/amzdb.py" ] && [ -f "$P/scripts/amz-step.sh" ] && ok "bot files" || no "bot files missing: bash install.sh"
[ -f "$A/config/models.env" ] && ok "config/models.env" || no "config/models.env missing: python3 $A/tools/models-setup.py <providers>"
[ "$(stat -f %Lp "$A/.secrets/helium.json" 2>/dev/null || stat -c %a "$A/.secrets/helium.json" 2>/dev/null)" = 600 ] && ! grep -q you@example.com "$A/.secrets/helium.json" &&
  ok ".secrets/helium.json" || no ".secrets/helium.json: fill it from setup/helium.json.example, then chmod 600"

grep -q '^const CEREBRO_MAX = 50, ' "$A/tools/common.js" && grep -q '; max=50; ' "$A/tools/cerebro-left.sh" &&
  grep -q 'await takeSearch(what);' "$A/tools/cerebro-export.js" && grep -q 'await takeSearch(what);' "$A/tools/cerebro-asin.js" &&
  ok "Cerebro limit: 50 searches in 24 hours" || no "the Cerebro limit was changed; it is fixed at 50 in 24 hours: git checkout the repo's files, then bash install.sh"

# 3. this install's own extra checks (config/hooks/doctor.sh prints OK/FAIL lines the same way), if it has any
if [ -x "$A/config/hooks/doctor.sh" ]; then r=$("$A/config/hooks/doctor.sh" 2>&1); rc=$?; [ -n "$r" ] && echo "$r"; [ $rc = 0 ] || bad=1; fi

# 4. Helium 10 and Amazon, through the bot's own tools
r=$("$A/tools/helium-ensure.sh" 2>&1) && ok "Helium 10: $r" || no "Helium 10: $r"
r=$("$A/tools/sv-history.sh" "kitchen timer" 2>&1); [[ $r == OK* ]] && ok "Helium search volume chart" || no "Helium chart: ${r:0:200}"
r=$("$A/tools/amazon-serp.sh" "kitchen timer" 2>&1); grep -q 'organic=[1-9]' <<< "$r" && ok "Amazon US page 1 ($(grep -o 'organic=[0-9]*' <<< "$r"))" ||
  no "Amazon: ${r:0:200}"

# 5. Telegram
tok=$(val "$HOME/.hermes/.env" TELEGRAM_BOT_TOKEN); chat=$(val "$P/.env" TELEGRAM_HOME_CHANNEL)
me=$(curl -s -m 15 "https://api.telegram.org/bot$tok/getMe" | jq -r '.result.id // empty')
[ -n "$me" ] && ok "Telegram bot token" || no "Telegram: TELEGRAM_BOT_TOKEN in ~/.hermes/.env is missing or wrong"
st=$(curl -s -m 15 "https://api.telegram.org/bot$tok/getChatMember?chat_id=$chat&user_id=$me" | jq -r '.result.status // .description')
case $st in member|administrator|creator) ok "Telegram group ($st)" ;;
  *) no "Telegram group \"$chat\": $st (TELEGRAM_HOME_CHANNEL in $P/.env; the bot must be in the group)" ;; esac
if [ "$1" = --telegram-test ]; then
  curl -s -m 15 "https://api.telegram.org/bot$tok/sendMessage" --data-urlencode "chat_id=$chat" \
    --data-urlencode "text=✅ amzhunter: الجروب متوصل، والكروت هتوصل هنا" | jq -e .ok >/dev/null && ok "test line posted" || no "test line not posted"
fi

# 6. every model in the chains
r=$("$A/tools/check-models.sh" 2>&1); rc=$?; sed 's/^/      /' <<< "$r"
[ $rc = 0 ] && ok "models (every step has a working model)" || no "models: log in or fix the lines marked FAIL above (INSTALL.md, step 4)"

# 7. Hermes runs the five jobs
jobs=$(hermes -p amzhunter cron list 2>/dev/null); miss=""
for j in hunter judge amazon images cerebro; do grep -q "amz-$j\$" <<< "$jobs" || miss="$miss amz-$j"; done
[ -z "$miss" ] && ok "5 cron jobs" || no "cron jobs missing:$miss (bash install.sh)"
hermes -p amzhunter gateway status 2>&1 | grep -qi running && ok "Hermes gateway running" ||
  no "Hermes gateway stopped: hermes -p amzhunter gateway install"

# 8. the bot's own tests (stub models and tools: they never touch the real database)
(cd "$A" && bash test_amzdb.sh >/dev/null 2>&1 && bash test_step.sh >/dev/null 2>&1 && bash test_chromium.sh >/dev/null 2>&1) && ok "tests" ||
  no "tests failed: cd ~/amzhunter && bash test_amzdb.sh && bash test_step.sh && bash test_chromium.sh"

[ $bad = 0 ] && echo "ALL OK" || echo "SOME CHECKS FAILED"
exit $bad
