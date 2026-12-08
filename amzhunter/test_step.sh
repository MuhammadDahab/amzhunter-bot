#!/bin/bash
# amz-step with stub tools and a stub model (amz-ask.sh): five --no-agent jobs side by side (owner, 2026-12-05),
# each through its own wrapper: cerebro pulls -> judge -> amazon searches -> hunter reads pages -> images photos
# -> hunter picks a web photo and reviews the niche -> images sends
set -e
SRC=$PWD; export HOME=$(mktemp -d) AMZ_NO_BROWSER_CHECK=1 AMZ_GAP_MIN=0 AMZ_GAP_RAND=1 AMZ_RUN_SECONDS=15
A=$HOME/amzhunter; S=$HOME/.hermes/profiles/amzhunter/scripts
W=$(ls -d $SRC/scripts 2>/dev/null || echo $SRC/../.hermes/profiles/amzhunter/scripts)
mkdir -p $A/tools $A/serp $A/prompts $S $HOME/ans; cp $SRC/amzdb.py $A/; cp $W/amz-step.sh $S/; cp $SRC/prompts/*.md $A/prompts/
D="/usr/bin/python3 $A/amzdb.py"
# the model chains (tools/models-setup.py): one provider = every step on it, the busy text steps on its cheaper model;
# several = each step's best provider first, the others behind it
MS="/usr/bin/python3 $SRC/tools/models-setup.py"
$MS claude-x > $HOME/one; grep -q '^VISION1="claude-x opus medium"' $HOME/one; grep -q '^JUDGE="claude-x sonnet low"' $HOME/one
grep -q '^PICK="claude-x haiku low"' $HOME/one
$MS openai-codex > $HOME/one; grep -q '^VISION2="openai-codex gpt-6.2-sol medium"' $HOME/one; grep -q '^JUDGE="openai-codex gpt-6-luna low"' $HOME/one
$MS opencode-go claude-x > $HOME/one; grep -q '^VISION1="opencode-go kimi-k3.1-pro -; claude-x opus medium"' $HOME/one
! $MS claude- > /dev/null 2>&1; ! $MS > /dev/null 2>&1
$MS openai-codex claude-main opencode-go > $HOME/one
grep -q '^VISION1="openai-codex gpt-6.2-sol medium; opencode-go kimi-k3.1-pro -; claude-main opus medium"' $HOME/one
grep -q '^JUDGE="opencode-go glm-5.3 -; claude-main sonnet low; openai-codex gpt-6-luna low"' $HOME/one
cmp -s $HOME/one $A/config/models.env
for r in cerebro amazon images judge hunter; do eval "$(echo $r | tr a-z A-Z)=\"bash $W/amz-step-$r.sh\""; done
Q='{"wakeAgent": false}'
asked() { grep -c "^$1" $HOME/asked 2>/dev/null || true; }

# the stub model: judge = every phrase ok unless listed in $HOME/reject; vision = $HOME/ans/<slug>.json;
# pick = picture 1; review = $HOME/ans/review.json. $HOME/fail = a usage window, $HOME/nojson = a chatty reply.
cat > $A/tools/amz-ask.sh <<'EOF'
#!/bin/bash
k=$(grep -o -m1 -e "You screen" -e "Competitors =" -e "You pick" -e "last check" -e "You list" "$3")
p=$(sed -n 's/^PHRASE: //p' "$3"); echo "$k|$1 $2|$p|$#|${AMZ_EFFORT:-}" >> $HOME/asked
{ [ -e $HOME/fail ] || [ -e "$HOME/fail-$1" ]; } && { echo "ERROR: $1: 429 usage limit {'resets_in_seconds': 7200}" >&2; exit 1; }
[ -e "$HOME/login-$1" ] && { echo "ERROR: $1 $2: Not logged in · Please run /login" >&2; exit 1; }
[ -e "$HOME/stall-$1" ] && { echo "ERROR: $1 $2: stream produced no output within 60.0s (no-progress timeout)" >&2; exit 1; }
[ -e $HOME/nojson ] && { echo "ERROR: no JSON in the reply: sure!" >&2; exit 2; }
[ -e $HOME/other ] && { echo '{"items": [{"phrase": "some other phrase", "ok": true}]}'; exit 0; }
case "$k" in
  "You screen") tail -1 "$3" | python3 -c 'import json,os,sys; r = open(os.path.expanduser("~/reject")).read().split("\n") if os.path.exists(os.path.expanduser("~/reject")) else []
print(json.dumps({"items": [{"phrase": p, "ok": p not in r, "reason": "", "niche": "", "seasonal": False} for p in json.load(sys.stdin)]}))' ;;
  "Competitors =") a=$HOME/ans/$(printf '%s' "$p" | tr ' ' '-'); [ -e $a.read ] && [ -e $a.2.json ] && a=$a.2; touch $a.read; cat $a.json ;;
  "You pick") echo '{"n": 1}' ;;
  "last check") cat $HOME/ans/review.json ;;
  "You list") a=$HOME/ans/names-$(printf '%s' "$p" | tr ' ' '-').json
    [ -e $a ] && cat $a || echo "{\"items\": [{\"phrase\": \"$p\", \"names\": []}]}" ;;
esac
EOF
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nfish mailbox,900,1,10\nduck mailbox,950,1,20\n' > $HOME/c.csv
cat > $S/amz-cerebro-pre.sh <<EOF
n=\$($D next-niche); [ -z "\$n" ] && { echo '{"wakeAgent": false}'; exit 0; }
[ "\$n" = can ] && { echo "NICHE: can"; echo "EXIT: 1 cerebro broke"; exit 0; }
[ "\$n" = lock ] && { echo "NICHE: lock"; echo "EXIT: 2 Helium needs a person"; exit 0; }
$D import "\$n" $HOME/c.csv; echo '{"wakeAgent": false}'
EOF
# Amazon: one organic result named after the phrase; "bird mailbox" fills 20 titles (a sure fail)
cat > $A/tools/amazon-serp.sh <<'EOF'
#!/bin/bash
s=$(printf '%s' "$1" | tr ' ' '-'); f=$HOME/amzhunter/serp/$s.json; echo "$1" >> $HOME/searched
n=1; [ "$1" = "bird mailbox" ] && n=20; [ "$1" = "elk mailbox" ] && n=5
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "asin": "%s-%d" % (sys.argv[2], i), "title": sys.argv[1] + " %d" % i, "sponsored": False, "img": "http://x/%s.jpg" % sys.argv[2]} for i in range(1, int(sys.argv[3]) + 1)], "shots": ["/tmp/%s-1.png" % sys.argv[2]]}))' "$1" "$s" $n > $f
echo "SERP $f organic=$n sponsored=0 deliver_to=US shots=1"
EOF
printf '#!/bin/bash\ntouch "$2"; echo "IMAGE $2"\n' > $A/tools/fetch-image.sh
# Helium's search volume chart: 3 months at 900 (trout mailbox 5,000); $HOME/sv-fail = Helium broken, sv-low-<slug> = 600
cat > $A/tools/sv-history.sh <<'EOF'
#!/bin/bash
[ -e $HOME/sv-fail ] && { echo "ERROR: search-volume chart 401"; exit 1; }
echo "$*" >> $HOME/sv-asked; f=$HOME/amzhunter/sv-$RANDOM.json
lim=""; [ -e $HOME/sv-limit ] && { set -- "$1"; lim=" limited=600"; }   # Helium's 429 after the first keyword
python3 -c 'import json,os,sys
def v(p): return 5000 if p.startswith("trout") else 600 if os.path.exists(os.path.expanduser("~/sv-low-" + p.replace(" ", "-"))) else 900
print(json.dumps({p: [{"month": m, "sv": v(p)} for m in ("2026-09", "2026-10", "2026-11")] for p in sys.argv[1:]}))' "$@" > $f
echo "OK $f n=$#$lim"
EOF
# Cerebro on a two-word phrase itself (its other names' candidates): one more keyword
cat > $A/tools/cerebro-keywords.sh <<'EOF'
#!/bin/bash
echo "$1" >> $HOME/kw-asked; f=$HOME/amzhunter/kw-$RANDOM.csv
printf 'Keyword Phrase,Search Volume\nfish shaped mailbox,40\n' > $f; echo "TOTAL 1"; echo "CSV $f rows=1"
EOF
# Amazon's search suggestions (only for phrases of 3+ words)
printf '#!/bin/bash\necho "$1" >> $HOME/suggest-asked; echo "$1 large"\n' > $A/tools/amazon-suggest.sh
# Cerebro reverse ASIN: the same two keywords for any product
cat > $A/tools/cerebro-asin.sh <<'EOF'
#!/bin/bash
echo "$1" >> $HOME/asin-asked; f=$HOME/amzhunter/asin-$1.csv
printf 'Keyword Phrase,Search Volume\ntrout mailbox,5000\nfish mailbox for kids,3000\n' > $f; echo "TOTAL 2"; echo "CSV $f rows=2"
EOF
cat > $A/tools/product-image.sh <<'EOF'
#!/bin/bash
j=$HOME/amzhunter/images/$(printf '%s' "$1" | tr ' ' '-')-web.json
echo '{"candidates":[{"n":1,"img":"http://x/web1.jpg","title":"Duck mailbox"}],"shots":["/tmp/web-1.png"]}' > $j
echo "IMAGES $j candidates=1 shots=1"
EOF
printf 'import json,sys\nfor r in json.load(sys.stdin): print(r["niche"], [c["caption"].split("\\n")[0] for c in r["cards"]], file=open(sys.argv[0] + ".sent", "a"))\n' > $A/tg.py
chmod +x $A/tools/*.sh

$D seed mailbox >/dev/null
test "$($CEREBRO)" = "$Q"; $D seen "fish mailbox" | grep -q "'status': 'new'"
test "$($HUNTER)" = "$Q"; test "$($AMAZON)" = "$Q"; test ! -e $HOME/searched   # nothing judged yet
test "$($JUDGE)" = "$Q"; test "$(asked "You screen|opencode-go glm-5.3")" = 1; $D seen "duck mailbox" | grep -q "'status': 'ok'"
test "$($HUNTER)" = "$Q"; test "$(asked Competitors)" = 0           # no Amazon page yet
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/searched)" = 2   # both searched in one run
$D seen "duck mailbox" | grep -q "'sv_avg': 900, 'sv_months': '900, 900, 900'"   # the 3-month average (owner, 2026-12-07)
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/searched)" = 2   # pages from today are not searched again
item() { echo "{\"phrase\":\"$1\",\"positions\":[1],\"image_pos\":$2,\"price\":20,\"unit_cost\":3,\"size_cm\":[10,10,5],\"fba_fee\":3,\"weight_kg\":0.4,\"expires\":false,\"seasonal\":false,\"note\":\"\"}"; }
item "fish mailbox" 1 > $HOME/ans/fish-mailbox.json; item "duck mailbox" 0 > $HOME/ans/duck-mailbox.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|openai-codex gpt-6.2-sol|fish mailbox|4|medium")" = 1   # prompt + 1 shot,
test "$(asked "Competitors =|claude-main opus|fish mailbox|4|medium")" = 1    # read again by another model: it would pass
$D seen "fish mailbox" | grep -q "'status': 'names'"; $D seen "duck mailbox" | grep -q "'status': 'names'"
test "$(asked Competitors)" = 4                                    # each page read twice, no more
# other names (owner, 2026-12-06): the competitors' reverse-ASIN keywords -> GLM picks the product's other names ->
# Amazon searches the top ones -> Sol reads them; the sellers are counted once each (by ASIN)
echo '{"items":[{"phrase":"fish mailbox","same":["trout mailbox"],"related":["fish mailbox for kids"]}]}' > $HOME/ans/names-fish-mailbox.json
test "$($CEREBRO)" = "$Q"; grep -qx "fish-mailbox-1" $HOME/asin-asked; test "$(grep -c . $HOME/asin-asked)" = 2
grep -qx "fish mailbox" $HOME/kw-asked; test ! -e $HOME/suggest-asked   # two words: Cerebro on the phrase, no suggestions
test "$($JUDGE)" = "$Q"; test "$(asked "You list|claude-main opus|fish mailbox")" = 1; test "$(asked "You list")" = 2   # a strong model
$D seen "duck mailbox" | grep -q "'status': 'pass'"                # no other name to search
test "$($AMAZON)" = "$Q"; grep -qx "trout mailbox" $HOME/searched; grep -q "for kids" $HOME/searched && exit 1   # related: listed only
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|fish mailbox")" = 3
$D seen "fish mailbox" | grep -q "'status': 'pass', 'reason': 'sellers counted on 1 other names'"
echo '{"candidates":[{"n":1,"img":"http://x/old.jpg","title":"lab rig"}],"shots":[]}' > $A/images/fish-mailbox-web.json   # an old web search
test "$($IMAGES)" = "$Q"; test -e $A/images/fish-mailbox.jpg; test -s $A/images/duck-mailbox-web.json
echo '{"drop":[{"phrase":"duck mailbox","reason":"photo is a fish"}]}' > $HOME/ans/review.json
test "$($HUNTER)" = "$Q"; test "$(asked "You pick|opencode-go deepseek-v4.1-flash|duck mailbox")" = 1; test "$(asked "You pick|.*|fish mailbox")" = 0   # it has Amazon's photo
test -e $A/images/duck-mailbox.jpg; test "$(asked "last check|claude-main opus|.*|medium")" = 1
test -s $A/state/send/mailbox.json; test ! -e $A/tg.py.sent        # the images worker sends it
grep -q "🔍 trout mailbox — 5,000" $A/state/send/mailbox.json          # the names go under the card
test "$($IMAGES)" = "$Q"; grep -q "fish mailbox" $A/tg.py.sent; grep -q "duck mailbox" $A/tg.py.sent && exit 1
test ! -e $A/state/send/mailbox.json

# a niche with no winner: no review, nothing sent; 20+ matching titles fail with no model
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nowl mailbox,900,1,10\nbird mailbox,900,1,10\n' > $HOME/c.csv
$D seed owl >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null
$AMAZON >/dev/null; $D seen "bird mailbox" | grep -q "20 page-1 titles match"
echo '{"phrase":"owl mailbox","positions":[1],"image_pos":1,"price":9,"unit_cost":3,"size_cm":[10,10,5],"fba_fee":6,"weight_kg":0.4,"expires":false,"seasonal":false,"note":""}' > $HOME/ans/owl-mailbox.json
test "$($HUNTER)" = "$Q"; $D seen "owl mailbox" | grep -q "'status': 'fail'"; test "$(asked "Competitors =|.*|bird")" = 0
test "$($IMAGES)" = "$Q"; test "$(grep -c . $A/tg.py.sent)" = 1; $D seen owl | grep -q "niche: reported"
test "$(asked "last check")" = 1

# the 3-month search volume (owner, 2026-12-07): no Amazon search before it; Helium broken = the phrase waits, no
# message; an average of 800 or less is filtered before Amazon
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nhen mailbox,900,1,10\nbee mailbox,900,1,10\n' > $HOME/c.csv
touch $HOME/sv-fail $HOME/sv-low-bee-mailbox; $D seed hen >/dev/null; test "$($CEREBRO)" = "$Q"; test "$($JUDGE)" = "$Q"
$D seen "hen mailbox" | grep -q "'status': 'ok'.*'sv_avg': None"
test "$($AMAZON)" = "$Q"; grep -q "sv-history: ERROR" $A/state/models.log   # the amazon role fetches them; Helium broken:
grep -q "hen mailbox" $HOME/searched && exit 1                      # no Amazon search before the average
touch $HOME/sv-limit; rm $HOME/sv-fail; test "$($AMAZON)" = "$Q"  # Helium's 429: what was read is kept, the chart rests
test "$(cat $A/state/pause-helium-chart)" -gt $(( $(date +%s) + 500 ))   # (bee is first: same judge time, then a-z)
$D seen "bee mailbox" | grep -q "average search volume 600 over 3 months (600, 600, 600) <= 800"
$D seen "hen mailbox" | grep -q "'sv_avg': None"; n=$(grep -c . $HOME/sv-asked)
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/sv-asked)" = $n   # resting: not asked again
rm $HOME/sv-limit $A/state/pause-helium-chart; test "$($AMAZON)" = "$Q"; $D seen "hen mailbox" | grep -q "'sv_avg': 900"
grep -qx "hen mailbox" $HOME/searched; grep -q "bee mailbox" $HOME/searched && exit 1
item "hen mailbox" 1 | sed 's/"weight_kg":0.4/"weight_kg":2/' > $HOME/ans/hen-mailbox.json   # (a quick fail: no leftovers)
test "$($HUNTER)" = "$Q"; $D seen "hen mailbox" | grep -q "'status': 'fail', 'reason': 'shipping \$6.00 is over 20%"
# a usage window (a failed call): the role pauses 15 min with no message; a chatty reply is asked once a run
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nfox mailbox,900,1,10\n' > $HOME/c.csv
$D seed fox >/dev/null; $CEREBRO >/dev/null; touch $HOME/fail
test "$($JUDGE)" = "$Q"; test "$(cat $A/state/judge-wait)" -gt $(( $(date +%s) + 7000 )); n=$(asked "You screen")   # until the reset
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $n           # paused: not asked again
rm $HOME/fail $A/state/pause-*; touch $HOME/nojson
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 1)); $D seen "fox mailbox" | grep -q "'status': 'new'"
rm $HOME/nojson; touch $HOME/other                                  # a reply about other phrases: asked once
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 2)); rm $HOME/other
echo "fox mailbox" > $HOME/reject
test "$($JUDGE)" = "$Q"; $D seen "fox mailbox" | grep -q "'status': 'rejected'"; test ! -e $A/tg.py.sent.alert
grep -q "429 usage limit" $A/state/models.log
# a page whose reply has no JSON is read once a run, not over and over; the next run tries again
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\ncat mailbox,900,1,10\n' > $HOME/c.csv
$D seed cat >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; touch $HOME/nojson
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|cat mailbox")" = 1; $D seen "cat mailbox" | grep -q "'status': 'ok'"
rm $HOME/nojson; item "cat mailbox" 1 > $HOME/ans/cat-mailbox.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|cat mailbox")" = 3; $D seen "cat mailbox" | grep -q "'status': 'names'"
# the second read sees sellers the first missed: both reads count, so 3 sellers at 900 searches is out
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nelk mailbox,900,1,10\n' > $HOME/c.csv
$D seed elk >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null
item "elk mailbox" 1 > $HOME/ans/elk-mailbox.json; item "elk mailbox" 1 | sed 's/"positions":\[1\]/"positions":[2,3]/' > $HOME/ans/elk-mailbox.2.json
test "$($HUNTER)" = "$Q"; $D seen "elk mailbox" | grep -q "'status': 'fail', 'reason': '3 competitors, search volume 900 under 10,000'"

# a plan that runs out never stops the bot (owner, 2026-12-06): ChatGPT spent -> Kimi reads the page; Claude logged
# out -> one alert and the next model answers
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nyak mailbox,900,1,10\n' > $HOME/c.csv
$D seed yak >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null
item "yak mailbox" 1 | sed 's/"positions":\[1\]/"positions":[]/' > $HOME/ans/yak-mailbox.json; touch $HOME/fail-openai-codex
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|opencode-go kimi-k3.1-pro|yak mailbox")" = 1   # first read: Kimi
test "$(asked "Competitors =|claude-main opus|yak mailbox")" = 1
test "$(cat $A/state/pause-openai-codex-gpt-6-2-sol)" -gt $(( $(date +%s) + 7000 )); test ! -e $A/state/hunter-wait
$D seen "yak mailbox" | grep -q "'status': 'names'"
rm $HOME/fail-openai-codex $A/state/pause-*; touch $HOME/login-claude-main
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nemu mailbox,900,1,10\n' > $HOME/c.csv
$D seed emu >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; item "emu mailbox" 1 > $HOME/ans/emu-mailbox.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|openai-codex gpt-6.2-sol|emu mailbox")" = 2   # second read falls to Sol
grep -q "Claude main محتاج تسجيل دخول" $A/state/alerts.log; test "$(grep -c "^alert" $A/tg.py.sent)" = 1
rm $HOME/login-claude-main $A/state/pause-*
# a stalled reply is no spent window: that model rests 2 min, not until a reset
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nant mailbox,900,1,10\n' > $HOME/c.csv
$D seed ant >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; item "ant mailbox" 0 > $HOME/ans/ant-mailbox.json
touch $HOME/stall-openai-codex; test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|opencode-go kimi-k3.1-pro|ant mailbox")" = 1
test "$(cat $A/state/pause-openai-codex-gpt-6-2-sol)" -le $(( $(date +%s) + 125 )); rm $HOME/stall-openai-codex $A/state/pause-*

# 130 new phrases = 6 calls of 25; with 4 lanes, lanes 1-2 run two in a row; a usage window while reading pages pauses the hunter quietly
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 130); do echo "dog mailbox $i,900,1,$i"; done; } > $HOME/c.csv
$D seed dog >/dev/null; $CEREBRO >/dev/null; n=$(asked "You screen")
test "$(JUDGE_LANES=4 $JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 6)); test "$($D to-judge)" = "[]"
$AMAZON >/dev/null; touch $HOME/fail
test "$($HUNTER)" = "$Q"; test -e $A/state/hunter-wait; rm $HOME/fail
$D seed can >/dev/null                                             # a failing Cerebro pull: never a message; failed after 3
for i in 1 2 3 4; do test "$($CEREBRO)" = "$Q"; done
$D seen can | grep -q "niche: failed"
# a person must act: the script itself sends one alert (the jobs deliver nothing), at most once an hour
$D seed lock >/dev/null; test "$($CEREBRO)" = "$Q"; test "$(grep -c '^alert' $A/tg.py.sent)" = 2   # the 1st: Claude login
test "$($CEREBRO)" = "$Q"; test "$(grep -c '^alert' $A/tg.py.sent)" = 2
grep -q "Helium/Cerebro" $A/state/alerts.log
echo STEP OK
