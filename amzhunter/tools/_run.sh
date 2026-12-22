#!/bin/bash
# _run.sh <tool> '<args json>' : شغّل common.js + <tool>.js جوه ego-browser (أو Chromium)، واطبع سطر النتيجة بس، وحوّله لـ exit code
# 0 = OK/CSV/SERP/IMAGES ، 2 = HUMAN ، 3 = WAIT (تستنى، مش عطل) ، 1 = ERROR
export PATH=$HOME/.local/bin:/opt/homebrew/bin:$PATH
A=$HOME/amzhunter; T=$A/tools; S=$A/state; tool=$1
mkdir -p "$S"

# نفس الأداة ماتسوقش الـ space بتاعها مرتين في نفس الوقت
# ponytail: قفل mkdir بسيط؛ لو فضل قفل قديم بعد kill -9 بيتكسر بعد 10 دقايق انتظار
lock=$S/${LOCK:-$tool}.lock
for _ in $(seq 600); do mkdir "$lock" 2>/dev/null && break; sleep 1; done
trap 'rmdir "$lock" 2>/dev/null' EXIT

# الأونر (2026-12-15): بحث Cerebro (كلمة أو ASIN) بس لو لسه فيه رصيد من الـ 50 في آخر 24 ساعة (tools/cerebro-left.sh)
case $tool in cerebro-export|cerebro-asin)
  read -r left free < <("$T/cerebro-left.sh")
  [ "${left:-0}" -gt 0 ] || { echo "WAIT: ${CEREBRO_PER_DAY:-50} Cerebro searches in the last 24 hours, the next at until=$free"; exit 3; } ;;
esac

printf '%s' "$2" > "$S/args-$tool.json"
log=$S/last-$tool.log
# config/hooks/browser.js (اختياري، لكل تسطيبة لوحدها) بيتحط بعد common.js؛ والأداة ممكن تكون في config/hooks كمان
H=$A/config/hooks; js=$T/$tool.js; [ -f "$js" ] || js=$H/$tool.js; hk=$H/browser.js; [ -f "$hk" ] || hk=/dev/null
# صفحات من غير لوجين Helium (أمازون وصور الويب) بتشتغل في Chromium من غير شباك حتى على الماك لو Playwright متسطّب
# (2026-12-22: ego lite بطّل يصوّر أي صفحة من 2026-12-17، وChromium على نفس الماك المقفول بيصوّر). Helium فاضل في ego: جلسة واحدة.
case $tool in amazon-serp|product-image) [ -d "$A/node_modules/playwright" ] && AMZ_BROWSER=${AMZ_BROWSER:-chromium} ;; esac
# ego lite على الماك؛ أي جهاز تاني (أو AMZ_BROWSER=chromium): Chromium عن طريق Playwright (chromium.mjs)
if [ "${AMZ_BROWSER:-}" != chromium ] && command -v ego-browser >/dev/null; then
  cat "$T/common.js" "$hk" "$js" | ego-browser nodejs >"$log" 2>&1
else
  cat "$T/common.js" "$hk" "$js" | node "$T/chromium.mjs" >"$log" 2>&1
fi

line=$(grep -E '^(OK( |$)|CSV |SERP |IMAGES |HUMAN: |WAIT: |ERROR: )' "$log" | tail -1)
if [ -z "$line" ]; then
  if grep -q 'complete the onboarding' "$log"; then
    line='HUMAN: finish the ego lite first-run onboarding window on the Mac, then rerun'
  else
    line="ERROR: $(grep -v '^\s*$' "$log" | tail -1 | cut -c1-300)"
  fi
fi
case $line in CSV*) grep '^TOTAL ' "$log" | tail -1 ;; esac   # cerebro-export: TOTAL قبل سطر CSV
echo "$line"
case $line in HUMAN:*) exit 2 ;; WAIT:*) exit 3 ;; ERROR:*) exit 1 ;; *) exit 0 ;; esac
