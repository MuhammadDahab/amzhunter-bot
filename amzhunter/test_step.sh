#!/bin/bash
# amz-step with stub tools and a stub model (amz-ask.sh): five --no-agent jobs side by side (owner, 2026-12-05),
# each through its own wrapper: cerebro pulls -> judge -> amazon searches -> hunter reads pages -> images photos
# -> hunter picks a web photo and reviews the niche -> images sends
set -e
SRC=$PWD; export HOME=$(mktemp -d) AMZ_NO_BROWSER_CHECK=1 AMZ_GAP_MIN=0 AMZ_GAP_RAND=1 AMZ_RUN_SECONDS=15
A=$HOME/amzhunter; S=$HOME/.hermes/profiles/amzhunter/scripts
W=$(ls -d $SRC/scripts 2>/dev/null || echo $SRC/../.hermes/profiles/amzhunter/scripts)
mkdir -p $A/tools $A/serp $A/prompts $S $HOME/ans; cp $SRC/amzdb.py $A/; cp $W/amz-step.sh $S/; cp $SRC/prompts/*.md $A/prompts/
D="python3 $A/amzdb.py"
# the model chains (tools/models-setup.py): one provider = every step on it, the busy text steps on its cheaper model;
# several = each step's best provider first, the others behind it
MS="python3 $SRC/tools/models-setup.py"
$MS claude-x > $HOME/one; grep -q '^VISION1="claude-x opus medium"' $HOME/one; grep -q '^JUDGE="claude-x sonnet low"' $HOME/one
grep -q '^PICK="claude-x haiku low"' $HOME/one
$MS openai-codex > $HOME/one; grep -q '^VISION2="openai-codex gpt-6.2-sol medium"' $HOME/one; grep -q '^JUDGE="openai-codex gpt-6-luna low"' $HOME/one
$MS opencode-go claude-x > $HOME/one; grep -q '^VISION1="opencode-go kimi-k3.1-pro -; claude-x opus medium"' $HOME/one
! $MS claude- > /dev/null 2>&1; ! $MS > /dev/null 2>&1
$MS claude-x openai-codex claude-y > $HOME/one                                  # two Claude logins: side by side, in the order given
grep -q '^VISION1="openai-codex gpt-6.2-sol medium; claude-x opus medium; claude-y opus medium"' $HOME/one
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
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nfish birdhouse,900,1,10\nduck birdhouse,950,1,20\n' > $HOME/c.csv
cat > $S/amz-cerebro-pre.sh <<EOF
n=\$($D next-niche); [ -z "\$n" ] && { echo '{"wakeAgent": false}'; exit 0; }
[ "\$n" = jar ] && { echo "NICHE: jar"; echo "EXIT: 1 cerebro broke"; exit 0; }
[ "\$n" = lock ] && { echo "NICHE: lock"; echo "EXIT: 2 Helium needs a person"; exit 0; }
$D import "\$n" $HOME/c.csv; echo '{"wakeAgent": false}'
EOF
# Amazon: one organic result named after the phrase; "bird birdhouse" fills 20 titles
cat > $A/tools/amazon-serp.sh <<'EOF'
#!/bin/bash
s=$(printf '%s' "$1" | tr ' ' '-'); f=$HOME/amzhunter/serp/$s.json; echo "$1" >> $HOME/searched
n=1; [ "$1" = "bird birdhouse" ] && n=20; [ "$1" = "elk birdhouse" ] && n=5
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "asin": "%s-%d" % (sys.argv[2], i), "title": sys.argv[1] + " %d" % i, "sponsored": False, "img": "http://x/%s.jpg" % sys.argv[2]} for i in range(1, int(sys.argv[3]) + 1)], "shots": ["/tmp/%s-1.png" % sys.argv[2]]}))' "$1" "$s" $n > $f
echo "SERP $f organic=$n sponsored=0 deliver_to=US shots=1"
EOF
printf '#!/bin/bash\ntouch "$2"; echo "IMAGE $2"\n' > $A/tools/fetch-image.sh
# Helium's search volume chart: 3 months at 900 (trout birdhouse 5,000); $HOME/sv-fail = Helium broken, sv-low-<slug> = 600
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
printf 'Keyword Phrase,Search Volume\nfish shaped birdhouse,40\n' > $f; echo "TOTAL 1"; echo "CSV $f rows=1"
EOF
# Amazon's search suggestions (only for phrases of 3+ words)
printf '#!/bin/bash\necho "$1" >> $HOME/suggest-asked; echo "$1 large"\n' > $A/tools/amazon-suggest.sh
# Cerebro reverse ASIN: the same two keywords for any product
cat > $A/tools/cerebro-asin.sh <<'EOF'
#!/bin/bash
echo "$1" >> $HOME/asin-asked; f=$HOME/amzhunter/asin-$1.csv
printf 'Keyword Phrase,Search Volume\ntrout birdhouse,5000\nfish birdhouse for kids,3000\n' > $f; echo "TOTAL 2"; echo "CSV $f rows=2"
EOF
cat > $A/tools/product-image.sh <<'EOF'
#!/bin/bash
j=$HOME/amzhunter/images/$(printf '%s' "$1" | tr ' ' '-')-web.json
echo '{"candidates":[{"n":1,"img":"http://x/web1.jpg","title":"Duck birdhouse"}],"shots":["/tmp/web-1.png"]}' > $j
echo "IMAGES $j candidates=1 shots=1"
EOF
printf 'import json,sys\nfor r in json.load(sys.stdin): print(r["niche"], [c["caption"].split("\\n")[0] for c in r["cards"]], file=open(sys.argv[0] + ".sent", "a"))\n' > $A/tg.py
chmod +x $A/tools/*.sh

$D seed birdhouse >/dev/null
test "$($CEREBRO)" = "$Q"; $D seen "fish birdhouse" | grep -q "'status': 'new'"
test "$($HUNTER)" = "$Q"; test "$($AMAZON)" = "$Q"; test ! -e $HOME/searched   # nothing judged yet
test "$($JUDGE)" = "$Q"; test "$(asked "You screen|opencode-go glm-5.3")" = 1; $D seen "duck birdhouse" | grep -q "'status': 'ok'"
test "$($HUNTER)" = "$Q"; test "$(asked Competitors)" = 0           # no Amazon page yet
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/searched)" = 2   # both searched in one run
$D seen "duck birdhouse" | grep -q "'sv_avg': 900, 'sv_all': 900, 'sv_year': None"   # the average since the first search (owner, 2026-12-10)
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/searched)" = 2   # pages from today are not searched again
item() { echo "{\"phrase\":\"$1\",\"positions\":[1],\"image_pos\":$2,\"price\":20,\"unit_cost\":3,\"size_cm\":[10,10,5],\"fba_fee\":3,\"weight_kg\":0.4,\"expires\":false,\"seasonal\":false,\"note\":\"\"}"; }
item "fish birdhouse" 1 > $HOME/ans/fish-birdhouse.json; item "duck birdhouse" 0 > $HOME/ans/duck-birdhouse.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|openai-codex gpt-6.2-sol|fish birdhouse|4|medium")" = 1   # prompt + 1 shot,
test "$(asked "Competitors =|claude-main opus|fish birdhouse|4|medium")" = 1    # read again by another model: it would pass
$D seen "fish birdhouse" | grep -q "'status': 'names'"; $D seen "duck birdhouse" | grep -q "'status': 'names'"
test "$(asked Competitors)" = 4                                    # each page read twice, no more
# other names (owner, 2026-12-06): the competitors' reverse-ASIN keywords -> GLM picks the product's other names ->
# Amazon searches the top ones -> Sol reads them; the sellers are counted once each (by ASIN)
echo '{"items":[{"phrase":"fish birdhouse","same":["trout birdhouse"],"related":["fish birdhouse for kids"]}]}' > $HOME/ans/names-fish-birdhouse.json
test "$($CEREBRO)" = "$Q"; grep -qx "fish-birdhouse-1" $HOME/asin-asked; test "$(grep -c . $HOME/asin-asked)" = 2
# the same competitors again within a day (two phrases of one product): their list is reused, no second search
test "$(grep -c . $A/state/asin-csv.tsv)" = 2
python3 -c 'import os,sqlite3; c=sqlite3.connect(os.path.expanduser("~/amzhunter/data/amzhunter.db")); c.execute("UPDATE phrases SET asin_csv=NULL WHERE phrase=?", ("fish birdhouse",)); c.commit()'
test "$($CEREBRO)" = "$Q"; test "$(grep -c . $HOME/asin-asked)" = 2
python3 -c 'import os,sqlite3; c=sqlite3.connect(os.path.expanduser("~/amzhunter/data/amzhunter.db")); print(c.execute("SELECT asin_csv FROM phrases WHERE phrase=?", ("fish birdhouse",)).fetchone()[0])' | grep -q "asin-fish-birdhouse-1.csv$"
test ! -e $HOME/kw-asked; test ! -e $HOME/suggest-asked   # two words: our own Cerebro rows, no search of its own (owner, 2026-12-15)
test "$($JUDGE)" = "$Q"; test "$(asked "You list|claude-main opus|fish birdhouse")" = 1; test "$(asked "You list")" = 2   # a strong model
$D seen "duck birdhouse" | grep -q "'status': 'pass'"                # no other name to search
test "$($AMAZON)" = "$Q"; grep -qx "trout birdhouse" $HOME/searched; grep -q "for kids" $HOME/searched && exit 1   # related: listed only
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|fish birdhouse")" = 3
$D seen "fish birdhouse" | grep -q "'status': 'pass', 'reason': 'sellers counted on 1 other names'"
echo '{"candidates":[{"n":1,"img":"http://x/old.jpg","title":"lab rig"}],"shots":[]}' > $A/images/fish-birdhouse-web.json   # an old web search
test "$($IMAGES)" = "$Q"; test -e $A/images/fish-birdhouse.jpg; test -s $A/images/duck-birdhouse-web.json
echo '{"drop":[{"phrase":"duck birdhouse","reason":"photo is a fish"}]}' > $HOME/ans/review.json
test "$($HUNTER)" = "$Q"; test "$(asked "You pick|opencode-go deepseek-v4.1-flash|duck birdhouse")" = 1; test "$(asked "You pick|.*|fish birdhouse")" = 0   # it has Amazon's photo
test -e $A/images/duck-birdhouse.jpg; test "$(asked "last check|claude-main opus|.*|medium")" = 1
test -s $A/state/send/birdhouse.json; test ! -e $A/tg.py.sent        # the images worker sends it
grep -q "🔍 trout birdhouse — 5,000" $A/state/send/birdhouse.json          # the names go under the card
test "$($IMAGES)" = "$Q"; grep -q "fish birdhouse" $A/tg.py.sent; grep -q "duck birdhouse" $A/tg.py.sent && exit 1
test ! -e $A/state/send/birdhouse.json

# a niche with no winner: no review, nothing sent; a page full of matching titles is read too (owner, 2027-01-02)
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nowl birdhouse,900,1,10\nbird birdhouse,900,1,10\n' > $HOME/c.csv
$D seed owl >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null
$AMAZON >/dev/null; $D seen "bird birdhouse" | grep -q "'status': 'ok'"
echo "{\"phrase\":\"bird birdhouse\",\"positions\":[$(seq -s, 1 20 | sed 's/,$//')],\"price\":20}" > $HOME/ans/bird-birdhouse.json
echo '{"phrase":"owl birdhouse","positions":[1],"image_pos":1,"price":9,"unit_cost":3,"size_cm":[10,10,5],"fba_fee":6,"weight_kg":0.4,"expires":false,"seasonal":false,"note":""}' > $HOME/ans/owl-birdhouse.json
test "$($HUNTER)" = "$Q"; $D seen "owl birdhouse" | grep -q "'status': 'fail'"; $D seen "bird birdhouse" | grep -q "20 competitors"
test "$($IMAGES)" = "$Q"; test "$(grep -c . $A/tg.py.sent)" = 1; $D seen owl | grep -q "niche: reported"
test "$(asked "last check")" = 1

# the search volume average (owner, 2026-12-10): no Amazon search before it; Helium broken = the phrase waits, no
# message; an average of 800 or less is filtered before Amazon
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nhen birdhouse,900,1,10\nbee birdhouse,900,1,10\n' > $HOME/c.csv
touch $HOME/sv-fail $HOME/sv-low-bee-birdhouse; $D seed hen >/dev/null; test "$($CEREBRO)" = "$Q"; test "$($JUDGE)" = "$Q"
$D seen "hen birdhouse" | grep -q "'status': 'ok'.*'sv_avg': None"
test "$($AMAZON)" = "$Q"; grep -q "sv-history: ERROR" $A/state/models.log   # the amazon role fetches them; Helium broken:
grep -q "hen birdhouse" $HOME/searched && exit 1                      # no Amazon search before the average
touch $HOME/sv-limit; rm $HOME/sv-fail; test "$($AMAZON)" = "$Q"  # Helium's 429: what was read is kept, the chart rests
test "$(cat $A/state/pause-helium-chart)" -gt $(( $(date +%s) + 500 ))   # (bee is first: same judge time, then a-z)
$D seen "bee birdhouse" | grep -q "search volume 600 (average since 2026-09) <= 800"
$D seen "hen birdhouse" | grep -q "'sv_avg': None"; n=$(grep -c . $HOME/sv-asked)
test "$($AMAZON)" = "$Q"; test "$(grep -c . $HOME/sv-asked)" = $n   # resting: not asked again
rm $HOME/sv-limit $A/state/pause-helium-chart; test "$($AMAZON)" = "$Q"; $D seen "hen birdhouse" | grep -q "'sv_avg': 900"
grep -qx "hen birdhouse" $HOME/searched; grep -q "bee birdhouse" $HOME/searched && exit 1
item "hen birdhouse" 1 | sed 's/"weight_kg":0.4/"weight_kg":2/' > $HOME/ans/hen-birdhouse.json   # (a quick fail: no leftovers)
test "$($HUNTER)" = "$Q"; $D seen "hen birdhouse" | grep -q "'status': 'fail', 'reason': 'shipping \$6.00 is over 20%"
# a usage window (a failed call): the role pauses 15 min with no message; a chatty reply is asked once a run
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nfox birdhouse,900,1,10\n' > $HOME/c.csv
$D seed fox >/dev/null; $CEREBRO >/dev/null; touch $HOME/fail
test "$($JUDGE)" = "$Q"; test "$(cat $A/state/judge-wait)" -gt $(( $(date +%s) + 7000 )); n=$(asked "You screen")   # until the reset
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $n           # paused: not asked again
rm $HOME/fail $A/state/pause-*; touch $HOME/nojson
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 1)); $D seen "fox birdhouse" | grep -q "'status': 'new'"
rm $HOME/nojson; touch $HOME/other                                  # a reply about other phrases: asked once
test "$($JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 2)); rm $HOME/other
echo "fox birdhouse" > $HOME/reject
test "$($JUDGE)" = "$Q"; $D seen "fox birdhouse" | grep -q "'status': 'rejected'"; test ! -e $A/tg.py.sent.alert
grep -q "429 usage limit" $A/state/models.log
# a page whose reply has no JSON is read once a run, not over and over; the next run tries again
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\ncat birdhouse,900,1,10\n' > $HOME/c.csv
$D seed cat >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; touch $HOME/nojson
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|cat birdhouse")" = 1; $D seen "cat birdhouse" | grep -q "'status': 'ok'"
rm $HOME/nojson; item "cat birdhouse" 1 > $HOME/ans/cat-birdhouse.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|.*|cat birdhouse")" = 3; $D seen "cat birdhouse" | grep -q "'status': 'names'"
# the second read sees sellers the first missed: both reads count, so 3 sellers at 900 searches is out
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nelk birdhouse,900,1,10\n' > $HOME/c.csv
$D seed elk >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null
item "elk birdhouse" 1 > $HOME/ans/elk-birdhouse.json; item "elk birdhouse" 1 | sed 's/"positions":\[1\]/"positions":[2,3]/' > $HOME/ans/elk-birdhouse.2.json
test "$($HUNTER)" = "$Q"; $D seen "elk birdhouse" | grep -q "'status': 'fail', 'reason': '3 competitors, search volume 900 under 10,000'"

# a plan that runs out never stops the bot (owner, 2026-12-06): ChatGPT spent -> Kimi reads the page; Claude logged
# out -> one alert and the next model answers
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nyak birdhouse,900,1,10\n' > $HOME/c.csv
$D seed yak >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null
item "yak birdhouse" 1 | sed 's/"positions":\[1\]/"positions":[]/' > $HOME/ans/yak-birdhouse.json; touch $HOME/fail-openai-codex
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|opencode-go kimi-k3.1-pro|yak birdhouse")" = 1   # first read: Kimi
test "$(asked "Competitors =|claude-main opus|yak birdhouse")" = 1
test "$(cat $A/state/pause-openai-codex-gpt-6-2-sol)" -gt $(( $(date +%s) + 7000 )); test ! -e $A/state/hunter-wait
$D seen "yak birdhouse" | grep -q "'status': 'names'"
rm $HOME/fail-openai-codex $A/state/pause-*; touch $HOME/login-claude-main
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nemu birdhouse,900,1,10\n' > $HOME/c.csv
$D seed emu >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; item "emu birdhouse" 1 > $HOME/ans/emu-birdhouse.json
test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|openai-codex gpt-6.2-sol|emu birdhouse")" = 2   # second read falls to Sol
grep -q "Claude main محتاج تسجيل دخول" $A/state/alerts.log; test "$(grep -c "^alert" $A/tg.py.sent)" = 1
rm $HOME/login-claude-main $A/state/pause-*
cp $A/tg.py.sent $HOME/sent.bak; touch $HOME/login-openai-codex; rm -f $A/state/last-alert   # a ChatGPT login names ChatGPT's own sign-in, not Claude's
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nlynx birdhouse,900,1,10\n' > $HOME/c.csv
$D seed lynx >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; item "lynx birdhouse" 1 > $HOME/ans/lynx-birdhouse.json
$HUNTER >/dev/null; grep -q "حساب openai-codex محتاج تسجيل دخول" $A/state/alerts.log; ! grep -q "Claude openai-codex" $A/state/alerts.log
test "$(grep -c "^alert" $A/tg.py.sent)" = 2; mv $HOME/sent.bak $A/tg.py.sent   # the later checks count alerts from here
rm $HOME/login-openai-codex $A/state/pause-*
# a stalled reply is no spent window: that model rests 2 min, not until a reset
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nant birdhouse,900,1,10\n' > $HOME/c.csv
$D seed ant >/dev/null; $CEREBRO >/dev/null; $JUDGE >/dev/null; $AMAZON >/dev/null; item "ant birdhouse" 0 > $HOME/ans/ant-birdhouse.json
touch $HOME/stall-openai-codex; test "$($HUNTER)" = "$Q"; test "$(asked "Competitors =|opencode-go kimi-k3.1-pro|ant birdhouse")" = 1
test "$(cat $A/state/pause-openai-codex-gpt-6-2-sol)" -le $(( $(date +%s) + 125 )); rm $HOME/stall-openai-codex $A/state/pause-*

# 130 new phrases = 6 calls of 25; with 4 lanes, lanes 1-2 run two in a row; a usage window while reading pages pauses the hunter quietly
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 130); do echo "dog birdhouse $i,900,1,$i"; done; } > $HOME/c.csv
$D seed dog >/dev/null; $CEREBRO >/dev/null; n=$(asked "You screen")
test "$(JUDGE_LANES=4 $JUDGE)" = "$Q"; test "$(asked "You screen")" = $((n + 6)); test "$($D to-judge)" = "[]"
$AMAZON >/dev/null; touch $HOME/fail
test "$($HUNTER)" = "$Q"; test -e $A/state/hunter-wait; rm $HOME/fail
$D seed jar >/dev/null                                             # a failing Cerebro pull: never a message; failed after 3
for i in 1 2 3 4; do test "$($CEREBRO)" = "$Q"; done
$D seen jar | grep -q "niche: failed"
# Helium "needs a person": written to alerts.log only, never to the group (owner)
$D seed lock >/dev/null; test "$($CEREBRO)" = "$Q"; test "$(grep -c '^alert' $A/tg.py.sent)" = 1   # the 1st: Claude login
grep -q "Helium/Cerebro" $A/state/alerts.log
$D drop lock >/dev/null

# at most 50 Cerebro searches in any 24 hours (owner, 2026-12-15): _run.sh refuses the 51st before any browser
cp $SRC/tools/_run.sh $SRC/tools/cerebro-left.sh $A/tools/; cp $SRC/scripts/amz-cerebro-pre.sh $S/; L=$A/state/cerebro-searches.log
now=$(date +%s); echo "$((now - 90000)) keyword old" > $L; for i in $(seq 49); do echo "$((now - 3600 + i)) keyword k$i" >> $L; done
read -r left free < <(bash $A/tools/cerebro-left.sh); test "$left" = 1   # the line a day old is not counted
echo "$((now - 10)) asin B0X" >> $L; read -r left free < <(bash $A/tools/cerebro-left.sh); test "$left" = 0; test "$free" = $((now - 3600 + 1 + 86400))
set +e; out=$(bash $A/tools/_run.sh cerebro-asin '{}'); rc=$?; set -e
read -r left _ < <(CEREBRO_PER_DAY=500 bash $A/tools/cerebro-left.sh); test "$left" = 0   # no setting raises it (owner, 2026-12-30)
(cat $SRC/tools/common.js; cat <<'EOF'
const n = async () => (await fs.readFile(SEARCH_LOG, "utf8")).trim().split("\n").length;
const no = async (w) => { try { await takeSearch(w); return ""; } catch (e) { return e.message; } };
const full = await fs.readFile(SEARCH_LOG, "utf8"), was = await n();
if (!/^WAIT: 50 Cerebro searches .* until=\d+$/.test(await no("keyword x")) || (await n()) !== was) throw new Error("the 51st search was allowed");
await fs.writeFile(SEARCH_LOG, full.split("\n").slice(0, -2).join("\n") + "\n");       // 49 made: one more, then none
if ((await no("keyword y")) || !(await no("keyword z"))) throw new Error("the 50th or 51st search");
await giveBack("keyword y"); if (await no("keyword y")) throw new Error("a refused search was counted");
// two accounts on one login: the one with fewer searches is next, a spent one waits (owner, 2027-01-02)
await fs.mkdir(`${ROOT}/.secrets`, { recursive: true });
const acc = async () => (await heliumAccount()).account_id, t = Math.floor(Date.now() / 1000), set = (o) => fs.writeFile(`${ROOT}/.secrets/helium.json`, JSON.stringify(o));
await set({ account_id: "7" }); if (await acc() !== "7") throw new Error("one account");
await set({ accounts: [{ id: "1", name: "a" }, { id: "2", name: "b" }] }); await fs.writeFile(SEARCH_LOG, "");
for (let i = 0; i < 50; i++) await takeSearch(`keyword k${i} acc=${await acc()}`);
const half = (await fs.readFile(SEARCH_LOG, "utf8")).match(/acc=1$/gm).length; if (half !== 25) throw new Error("not shared evenly: " + half);
if (!(await no("keyword over acc=2"))) throw new Error("two accounts raised the limit");
await fs.writeFile(SEARCH_LOG, ""); const gone = { evaluate: async () => true };
await noUses(gone, await heliumAccount()).catch((e) => { if (!/until=/.test(e.message) || parseInt(e.message.split("until=")[1]) > t + 120) throw e; });
if (await acc() !== "2") throw new Error("the spent account was used again");
await fs.rm(SPENT); await fs.rm(`${ROOT}/.secrets/helium.json`);
await fs.writeFile(SEARCH_LOG, full); process.exit(0);
EOF
) > $HOME/cap.mjs; node $HOME/cap.mjs
for t in cerebro-export cerebro-asin; do   # counted before the click, in both tools
  awk '/await takeSearch\(/ { t = NR } /data-testid="getkeywords"\]\x27, \{ label/ { c = NR } END { exit !(t && c && t < c) }' $SRC/tools/$t.js; done
test $rc = 3; [[ $out == "WAIT: 50 Cerebro searches in the last 24 hours, the next at until=$free" ]]; test ! -e $A/state/args-cerebro-asin.json
printf '#!/bin/bash\necho "$1" >> $HOME/export-asked; echo "WAIT: no uses until=%s"; exit 3\n' $((now + 999)) > $A/tools/cerebro-export.sh; chmod +x $A/tools/cerebro-export.sh
$D seed gnu >/dev/null; test "$($CEREBRO)" = "$Q"; test ! -e $HOME/export-asked   # the 50 are made: no niche is claimed
$D seen gnu | grep -q "niche: queued"
: > $L; test "$($CEREBRO)" = "$Q"; grep -qx gnu $HOME/export-asked              # a WAIT from the tool: back to the queue, no attempt
$D seen gnu | grep -q "niche: queued"
test "$(python3 -c 'import os,sqlite3; print(sqlite3.connect(os.path.expanduser("~/amzhunter/data/amzhunter.db")).execute("SELECT attempts FROM niches WHERE name=?", ("gnu",)).fetchone()[0])')" = 0
test "$(cat $A/state/pause-cerebro)" = $((now + 999)); test "$($CEREBRO)" = "$Q"; test "$(grep -c . $HOME/export-asked)" = 1   # resting

# Helium down (plan ended, logged out): no attempt is counted, the group hears once per outage (owner, 2026-12-25)
cp $SRC/tools/cerebro-export.sh $SRC/tools/helium-wait.sh $A/tools/; rm -f $A/state/pause-cerebro; $D seed heron >/dev/null
printf '#!/bin/bash\ncat $HOME/ensure; exit 1\n' > $A/tools/helium-ensure.sh; chmod +x $A/tools/*.sh
echo 'ERROR: Helium account id=1 is on the "Free" plan, expected Diamond: fix account_id' > $HOME/ensure; n0=$(grep -c "^alert" $A/tg.py.sent || true)
for i in 1 2 3 4; do rm -f $A/state/pause-cerebro $A/state/last-alert; test "$($CEREBRO)" = "$Q"; done
$D seen heron | grep -q "niche: queued"; test "$(cat $A/state/pause-cerebro)" -gt $(( $(date +%s) + 1700 ))
test $(( $(grep -c "^alert" $A/tg.py.sent) - n0 )) = 1
echo 'ERROR: page.goto failed: net::ERR_FAILED' > $HOME/ensure; rm -f $A/state/pause-cerebro; test "$($CEREBRO)" = "$Q"   # a passing fault: 5 min
test "$(cat $A/state/pause-cerebro)" -lt $(( $(date +%s) + 400 )); $D seen heron | grep -q "niche: queued"

# a short network cut: no alert, no search, one reset at a time; one alert after 30 minutes; cleared when it is back (owner, 2026-12-25)
mkdir -p $A/config/hooks; printf '#!/bin/bash\n[ -e $HOME/netok ] || { echo slow; exit 1; }\n' > $A/config/hooks/net-check.sh
printf '#!/bin/bash\necho r >> $HOME/resets\n' > $A/config/hooks/net-reset.sh; chmod +x $A/config/hooks/*.sh
rm -f $A/state/pause-cerebro $A/state/last-alert; n0=$(grep -c "^alert" $A/tg.py.sent || true); sent() { echo $(( $(grep -c "^alert" $A/tg.py.sent) - n0 )); }
test "$($CEREBRO)" = "$Q"; test "$(sent)" = 0; test -e $A/state/net-down; test "$(grep -c r $HOME/resets)" = 1; test ! -e $A/state/pause-cerebro
mkdir $A/state/net-reset.lock; test "$($CEREBRO)" = "$Q"; test "$(grep -c r $HOME/resets)" = 1; rmdir $A/state/net-reset.lock   # another role resets it now
echo $(( $(date +%s) - 1900 )) > $A/state/net-down
for i in 1 2; do rm -f $A/state/last-alert; test "$($CEREBRO)" = "$Q"; done; test "$(sent)" = 1
touch $HOME/netok; test "$($CEREBRO)" = "$Q"; test ! -e $A/state/net-down; test ! -e $A/state/net-told; rm -r $A/config/hooks

# Amazon and web-image pages go to Chromium when Playwright is there, Helium stays in ego lite (2026-12-22)
mkdir -p $HOME/.local/bin
for b in node:chromium ego-browser:ego; do printf '#!/bin/bash\ncat >/dev/null; echo OK %s\n' ${b#*:} > $HOME/.local/bin/${b%:*}; chmod +x $HOME/.local/bin/${b%:*}; done
which_browser() { (unset AMZ_BROWSER; [ -z "$2" ] || export AMZ_BROWSER=$2; bash $A/tools/_run.sh $1 '{}'); }
touch $A/tools/{common.js,amazon-serp.js,product-image.js,helium-ensure.js}
test "$(which_browser amazon-serp)" = "OK ego"                                  # no Playwright: as before
mkdir -p $A/node_modules/playwright
test "$(which_browser amazon-serp)" = "OK chromium"; test "$(which_browser product-image)" = "OK chromium"
test "$(which_browser helium-ensure)" = "OK ego"; test "$(which_browser amazon-serp ego)" = "OK ego"
# page 1 from the install's own source (config/hooks/amazon-page.sh); when it fails, the browser does the page (2027-01-02)
cp $SRC/tools/amazon-serp.sh $A/tools/; mkdir -p $A/config/hooks; h=$A/config/hooks/amazon-page.sh
printf '#!/bin/bash\necho "SERP browser"\n' > $A/tools/_run.sh; chmod +x $A/tools/_run.sh
test "$(bash $A/tools/amazon-serp.sh "owl lamp")" = "SERP browser"
printf '#!/bin/bash\necho noise; echo "SERP $2 organic=1"\n' > $h; chmod +x $h
test "$(bash $A/tools/amazon-serp.sh "owl lamp")" = "SERP $A/serp/owl-lamp.json organic=1"
printf '#!/bin/bash\necho "no searches left"; exit 1\n' > $h
test "$(bash $A/tools/amazon-serp.sh "owl lamp")" = "SERP browser"; grep -q "amazon-page hook: no searches left" $A/state/models.log

rm $h; mkdir -p $A/.secrets; echo 'SERPAPI_KEY=k1' > $A/.secrets/serpapi.env; cp $SRC/tools/serpapi-page.sh $A/tools/   # a key alone is enough
cat > $A/tools/fetch_page1.py <<'EOF'
import json, os, sys
if os.environ["SERPAPI_KEY"] != "k1" or os.path.exists(os.path.expanduser("~/spent")): sys.exit("SerpApi error: out of searches")
d = "runs/owl-lamp"; os.makedirs(d); open(d + "/sheet.jpg", "w").write("x")
json.dump({"organic_results": [{"asin": "B1", "thumbnail": "http://x/1.jpg"}]}, open(d + "/raw.json", "w"))
json.dump({"sponsored_removed": 2, "organic": [{"n": 1, "asin": "B1", "title": "Owl lamp", "price": 9.5, "reviews": 3, "image": "x", "link": "y"}]}, open(d + "/results.json", "w"))
EOF
bash $A/tools/amazon-serp.sh "owl lamp" | grep -q "^SERP $A/serp/owl-lamp.json organic=1 sponsored=2 .*source=serpapi"
python3 -c 'import json,sys; d = json.load(open(sys.argv[1])); r = d["results"][0]
assert (r["pos"], r["price"], r["img"], r["sponsored"]) == (1, "$9.50", "http://x/1.jpg", False) and open(d["shots"][0]).read() == "x"' $A/serp/owl-lamp.json
touch $HOME/spent; test "$(bash $A/tools/amazon-serp.sh "owl lamp")" = "SERP browser"

# a hung browser page is replaced by a new one and closed; a live one is kept (2026-12-27)
hang=$(mktemp -d); mkdir -p "$hang/amzhunter/state"; (cat "$SRC/tools/common.js"; cat <<'EOF'
const mk = (id, ev) => ({ id, targetId: id, evaluate: ev, close: async function () { this.closed = true; } });
for (const [ev, want] of [[async () => { throw new Error("timed out"); }, "new"], [async () => 1, "old"]]) {
  const old = mk("old", ev), fresh = mk("new", async () => 1);
  const task = { spaceId: 1, pages: async () => [old], tabs: async () => [], newPage: async () => fresh };
  globalThis.listTaskSpaces = async () => []; globalThis.taskSpace = async () => task;
  const { page } = await openSpace("t");
  if (page.id !== want || !!old.closed !== (want === "new")) throw new Error("hung page: got " + page.id);
}
process.exit(0);
EOF
) > "$hang/t.mjs"; HOME=$hang node "$hang/t.mjs"; rm -rf "$hang"
echo STEP OK
