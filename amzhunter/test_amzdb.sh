#!/bin/bash
# smoke test: full pipeline on a temp DB
set -e
export HOME=$(mktemp -d)
D="python3 -I $PWD/amzdb.py"
# the judge-approved phrases' 3-month average (owner, 2026-12-07) = their Cerebro number here; tested at the end
fill() { python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
c.execute('UPDATE phrases SET sv_avg=sv WHERE sv_avg IS NULL AND status IN (\'new\', \'ok\')'); c.commit()"; }
cat > $HOME/c.csv <<'CSV'
Keyword Phrase,ABA Total Click Share,Keyword Sales,Cerebro IQ Score,Search Volume,Search Volume Trend,Competing Products,CPR,Title Density
coffee mug,x,"1,627","1,438","143,755",14%,">100,000",200,14
cow tumbler,x,13,430,859,16%,">2,000",11,15
cow tea kettle,x,0,"1,858",394,42%,212,8,0
locking mailbox post mount,x,210,900,"1,240",5%,300,8,1
mailbox,x,500,900,"30,000",5%,300,8,3
stanley mailbox,x,20,900,"2,000",5%,300,8,0
mailbox flag,x,-,-,-,-,-,-,-
CSV
$D seed mailbox can
test "$($D next-niche)" = "mailbox"
test -z "$($D next-niche)"            # one at a time
$D import mailbox $HOME/c.csv | tee /dev/stderr | grep -q "candidates=2"
fill
$D to-judge | grep -q "locking mailbox post mount"
echo '{"items":[{"phrase":"locking mailbox post mount","ok":true,"reason":"product","niche":"mailbox posts"},{"phrase":"x","ok":true,"reason":"","niche":"big red mailbox post"},{"phrase":"stanley mailbox","ok":false,"reason":"brand","niche":"Mailbox"}]}' | $D judge - | grep -q "ok=1 rejected=1 new_niches=1"
fill
$D seen "mailbox posts" | grep -q "niche: queued"   # mined from the judge; "mailbox" was a duplicate
# a model that "fixes" a broken Cerebro letter still gets its verdict saved (else the phrase is asked again every run)
python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
c.execute(\"INSERT INTO phrases(phrase, niche, status) VALUES ('acordion para nin\u0308os', 'mailbox', 'new')\"); c.commit()"
echo '{"items":[{"phrase":"acordion para ni\u00f1os","ok":false,"reason":"spanish","niche":""}]}' | $D judge - | grep -q "ok=0 rejected=1"
python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
assert c.execute(\"SELECT status FROM phrases WHERE phrase LIKE 'acordion%'\").fetchone()[0] == 'rejected'"
test "$($D to-check)" = "locking mailbox post mount"
test -z "$($D report)"                # still waiting on nothing? no: all judged/checked? -> ok left
cat > $HOME/s.json <<'J'
{"results":[{"pos":1,"title":"Locking Mailbox Post Mount Kit","sponsored":true},{"pos":2,"title":"Heavy Duty Locking Mailbox with Post Mount","sponsored":false,"reviews":120,"price":"$10.00"},{"pos":3,"title":"Mailbox Post","sponsored":false,"price":"$99.00"},{"pos":4,"title":"Rural mailbox locking post-mount","sponsored":false,"price":"$1,020.00"}]}
J
$D titles $HOME/s.json | head -2
$D serp "locking mailbox post mount" $HOME/s.json "2,4" | tee /dev/stderr | grep -q "PASS .*competitors=2 title_hits=2 organic=3"
test -z "$($D report)"                # the passing phrase has no photo yet
test "$($D need-image)" = "$(printf 'locking mailbox post mount\t')"
$D set-image "locking mailbox post mount" ""
test -z "$($D need-image)"
$D report | tee /dev/stderr | grep -q "<b>locking mailbox post mount</b>"
$D report mailbox | grep -q "^متوسط السيرش فوليوم (آخر 3 شهور): 1,240$"
$D report mailbox | grep -q "^متوسط السعر: 515.00 دولار$"
# fba_fee: the script adds the 15% referral fee; the under-$15 rule sees the real average price
cat > $HOME/c2.csv <<'CSV'
Keyword Phrase,Search Volume,Title Density,Competing Products
silicone mailbox cover,900,1,100
rubber mailbox cover,900,1,100
steel mailbox cover,900,1,100
foam mailbox cover,900,1,100
CSV
$D seed cover >/dev/null; $D import cover $HOME/c2.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
printf '{"results":[{"pos":1,"title":"Silicone mailbox cover","price":"$10.00"},{"pos":2,"title":"Mailbox cover","price":"$12.00"}]}' > $HOME/s2.json
printf 'silicone mailbox cover\t%s\n' $HOME/s2.json > $HOME/b2.tsv
echo '{"items":[{"phrase":"silicone mailbox cover","positions":[1,2],"image_pos":1,"price":30,"unit_cost":1,"shipping":1,"fba_fee":3,"weight_kg":0.2}]}' |
  $D serp-apply $HOME/b2.tsv | grep -q "^FAIL silicone mailbox cover .*price \$11.00 under"   # 2 competitors under $15
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); assert c.execute("select fees from phrases where phrase=?", ("silicone mailbox cover",)).fetchone()[0] == 4.65' $HOME/amzhunter/data/amzhunter.db   # 3 + 15% of 11
# a would-be pass read with --hold waits as 'check'; its second read counts every position either read picked
printf '{"results":[{"pos":1,"title":"A","price":"$20.00"},{"pos":2,"title":"B","price":"$20.00"},{"pos":3,"title":"C","price":"$20.00"}]}' > $HOME/s4.json
printf 'steel mailbox cover\t%s\n' $HOME/s4.json > $HOME/b4.tsv
it() { echo "{\"items\":[{\"phrase\":\"steel mailbox cover\",\"positions\":[$1],\"image_pos\":1,\"price\":20,\"unit_cost\":3,\"fba_fee\":3,\"weight_kg\":0.3,\"size_cm\":[10,10,5]}]}"; }
it 1,2 | $D serp-apply $HOME/b4.tsv --hold | grep -q "^CHECK steel mailbox cover competitors=2"
test "$($D to-recheck)" = "$(printf 'steel mailbox cover\t%s' $HOME/s4.json)"
it 2,3 | $D serp-apply $HOME/b4.tsv --hold | grep -q "^FAIL steel mailbox cover competitors=3 .*search volume 900 under"
test -z "$($D to-recheck)"
# 8+ titles with the whole phrase are 8+ competitors, whatever the model counted (it said 3 on a page of 45);
# fewer such titles leave the model's count alone (accessories and keyword stuffing carry the words too)
python3 -c 'import json; print(json.dumps({"results": [{"pos": i, "title": "Rubber Mailbox Cover %d" % i, "price": "$20.00"} for i in range(1, 9)]
  + [{"pos": 9, "title": "Foam mailbox cover"}, {"pos": 10, "title": "Foam mailbox cover kit"}]}))' > $HOME/s3.json
printf 'rubber mailbox cover\t%s\nfoam mailbox cover\t%s\n' $HOME/s3.json $HOME/s3.json > $HOME/b3.tsv
item='"image_pos":1,"price":20,"unit_cost":3,"fba_fee":3,"weight_kg":0.5'
echo "{\"items\":[{\"phrase\":\"rubber mailbox cover\",\"positions\":[],$item,\"size_cm\":[10,10,5]},
  {\"phrase\":\"foam mailbox cover\",\"positions\":[9],$item,\"size_cm\":[30,30,10]}]}" | $D serp-apply $HOME/b3.tsv > $HOME/o3
grep -q "^FAIL rubber mailbox cover competitors=8 .*(8 competitors)" $HOME/o3
grep -q "^FAIL foam mailbox cover competitors=1 .*shipping \$5.40 is over 20% of the price \$20.00 (ships as 1.8 kg)" $HOME/o3   # 30x30x10 cm / 5000
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); assert c.execute("select ship_cost, ship_kg, positions from phrases where phrase=?", ("foam mailbox cover",)).fetchone() == (5.4, 1.8, "9")' $HOME/amzhunter/data/amzhunter.db
# title prefilter: 7 matching organic titles (more than MAX_COMPETITORS) = fail with no model; 6 = goes to the model
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "title": "Tin can 1 pack, style %d" % i} for i in range(1, int(sys.argv[1]) + 1)]}))' 7 > $HOME/t20.json
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "title": "Tin can 1 pack, style %d" % i} for i in range(1, int(sys.argv[1]) + 1)]}))' 6 > $HOME/t19.json
test -z "$($D report)"                # reported once only
$D review-fail "locking mailbox post mount" "photo is a mailbox, not a mount" | grep -q "^review-failed"
$D report mailbox | grep -q "locking mailbox post mount" && exit 1
test "$($D next-niche)" = "can"       # seeds before mined
# cap: 22 approved phrases in one niche -> only the CHECK_PER_NICHE (20) lowest Cerebro competition get checked
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 22); do echo "tin can $i,900,1,$((i*40))"; done; } > $HOME/k.csv
$D import can $HOME/k.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
test "$($D to-check 1)" = "tin can 1"  # lowest competition first
$D seen "tin can 22" | grep -q "'status': 'skip'"
$D seen "tin can 21" | grep -q "'status': 'skip'"
$D seen "tin can 20" | grep -q "'status': 'ok'"
# judge cap: a broad niche keeps only JUDGE_PER_NICHE (150) lowest-competition phrases for the judge
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 160); do echo "steel masher $i,900,1,$((1000-i))"; done; } > $HOME/m.csv
$D seed masher >/dev/null
$D import masher $HOME/m.csv | grep -q "candidates=160 skipped=10"
$D seen "steel masher 1" | grep -q "not judged: Cerebro competing 999"
$D seen "steel masher 160" | grep -q "'status': 'new'"
$D seen "mailbox posts" | grep -q "niche: queued"       # judge niches only; passing phrases are not niches
$D seen "big red mailbox post" | grep -q "niche: no"     # more than 2 words is never a niche
$D drop "mailbox posts" | grep -q "^dropped"
$D report "mailbox" | grep -q "mailbox posts" && exit 1   # the report has no niche list
# the owner's rules on the vision model's read (2026-12-03)
python3 -I -c '
import sys; sys.path.insert(0, sys.argv[1]); from amzdb import verdict as v
ok = dict(price=20, unit_cost=3, shipping=2, amazon_fees=6, weight_kg=0.4)
assert v(2, ok) == ("pass", "")
assert v(8, ok)[0] == "fail"
assert v(2, dict(ok, expires=True))[0] == "fail"
assert v(2, dict(ok, weight_kg=1.3, shipping=3.9, unit_cost=5))[0] == "pass"   # 1.3 kg, $20: shipping 19.5% of the price
assert v(2, dict(ok, price=90, ship_kg=1.1, shipping=3.3, unit_cost=20))[0] == "pass"          # owner 2026-12-08: no fixed kg cap
assert v(2, dict(ok, ship_kg=2.1, shipping=6.3, unit_cost=7)) == ("fail", "shipping $6.30 is over 20% of the price $20.00 (ships as 2.1 kg)")
assert v(2, dict(ok, shipping=3.5))[1].startswith("shipping $3.50 costs more")   # shipping above the factory price
assert v(5, dict(ok, shipping=3.5, seasonal=True))[0] == "fail"                 # seasonal too
assert v(2, dict(ok, price=16, unit_cost=8, amazon_fees=7))[1].startswith("no profit")
assert v(30, dict(ok, seasonal=True)) == ("fail", "30 competitors")   # more than 6 sellers is out, seasonal too
assert v(5, dict(ok, seasonal=True, sv=12000))[0] == "seasonal"   # listed with its seller count
# owner 2026-12-06: up to 2 sellers at any search volume; 3 to 6 only with 10,000+ searches; 7+ never
assert v(2, dict(ok, sv=900)) == ("pass", "")
assert v(3, dict(ok, sv=9999)) == ("fail", "3 competitors, search volume 9,999 under 10,000")
assert v(3, dict(ok, sv=9999, seasonal=True))[0] == "fail"
assert v(6, dict(ok, sv=10000)) == ("pass", "")
assert v(7, dict(ok, sv=40000)) == ("fail", "7 competitors")
cheap = dict(price=12, unit_cost=1.5, shipping=1.5, amazon_fees=4)   # costs 7, profit 5
assert v(0, cheap)[0] == "pass"                                     # no competitor, cost <= 7
assert v(1, cheap)[0] == "fail"                                     # one competitor needs profit > 7
assert v(1, dict(cheap, price=14.5))[0] == "pass"                   # profit 7.5
assert v(0, dict(cheap, unit_cost=2))[0] == "fail"                  # costs 7.5
assert v(2, dict(cheap, price=14.5))[0] == "fail"                   # two competitors under $15
' "$PWD"
$D prefilter "tin can 1" $HOME/t19.json | grep -q . && exit 1
$D prefilter "tin can 1" $HOME/t20.json | grep -q "^FAIL tin can 1 title_hits=7"
$D seen "tin can 1" | grep -q "'status': 'fail'"
python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from amzdb import norm; assert norm("\ufffcCan  Opener\u200b") == "can opener"' "$PWD"
# other names (owner, 2026-12-06): after its second read a would-be winner waits as 'names'; the sellers of the top
# other names its product sells under (picked from the competitors' reverse-ASIN keywords) count too, by ASIN
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nglass mailbox lid,900,1,10\nbrass mailbox lid,900,1,10\niron mailbox lid,900,1,10\n' > $HOME/c5.csv
$D seed lid >/dev/null; $D import lid $HOME/c5.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
for p in glass brass iron; do
  printf '{"results":[{"pos":1,"asin":"%s1","title":"%s mailbox lid","price":"$20.00"},{"pos":2,"asin":"Z2","title":"Mailbox post"}]}' $p $p > $HOME/s-$p.json
  printf '%s mailbox lid\t%s\n' $p $HOME/s-$p.json > $HOME/b-$p.tsv
  one() { echo "{\"items\":[{\"phrase\":\"$p mailbox lid\",\"positions\":[1],\"image_pos\":1,\"price\":20,\"unit_cost\":3,\"fba_fee\":3,\"weight_kg\":0.3,\"size_cm\":[10,10,5]}]}"; }
  one | $D serp-apply $HOME/b-$p.tsv --hold | grep -q "^CHECK"
  one | $D serp-apply $HOME/b-$p.tsv --hold | grep -q "^NAMES $p mailbox lid competitors=1"
done
$D to-asin | grep -qx "$(printf 'glass mailbox lid\tglass1')"
printf 'Keyword Phrase,Search Volume,Cerebro IQ Score\nglass mailbox lid,900,1\nglass mailbox lid large,"5,000",1\nmail box glass lid,"3,000",1\nletterbox cover,2000,1\npost box cover,1500,1\nmailbox,90000,1\ntiny glass lid,50,1\n' > $HOME/r5.csv
$D asin-import "glass mailbox lid" $HOME/r5.csv; $D asin-import "brass mailbox lid" ""; $D asin-import "iron mailbox lid" ""
test "$($D to-names)" = "[]"   # three words: it waits for Amazon's suggestions too (owner, 2026-12-08)
$D to-suggest | grep -qx "$(printf 'glass mailbox lid\tmailbox lid')"; test -z "$($D to-kw)"   # never Cerebro on a 3-word phrase
echo '["Mailbox Lid Cover", "glass mailbox lid"]' | $D suggest-apply "glass mailbox lid" -
for p in brass iron; do echo '[]' | $D suggest-apply "$p mailbox lid" -; done; test -z "$($D to-suggest)"
$D to-names | python3 -c 'import json,sys; d = {x["phrase"]: x for x in json.load(sys.stdin)}; g = d["glass mailbox lid"]
assert g["titles"] == ["glass mailbox lid"] and g["keywords"][0] == ["mailbox", 90000], g
assert ["tiny glass lid", 50] in g["keywords"] and "glass mailbox lid" not in [k for k, v in g["keywords"]]   # any search / never itself
assert ["mailbox lid cover", None] in g["keywords"], g   # Amazon suggestions have no number
assert "glass mailbox lid" in [k for k, v in d["brass mailbox lid"]["keywords"]]   # no reverse ASIN: our own Cerebro rows'
echo '{"items":[{"phrase":"glass mailbox lid","what":"a glass lid for a mailbox","names":["glass mailbox lid large","mail box glass lid","letterbox cover","post box cover","Letterbox  Covers","glass mailbox lid"]},
  {"phrase":"brass mailbox lid","same":["brass letterbox"],"related":["mailbox","brass letterbox"]},{"phrase":"iron mailbox lid","related":["iron lid"]}]}' | $D names-apply - > $HOME/o5
grep -qx "NAMES brass mailbox lid same=1" $HOME/o5   # an old "related" list is ignored
grep -qx "NAMES glass mailbox lid same=4" $HOME/o5
grep -q "^PASS iron mailbox lid competitors=1 (phrase 1, 0 other names)" $HOME/o5                            # nothing to search
# every name gets its Helium history first: any search keeps it, and the highest averages go to Amazon (owner, 2026-12-08)
test -z "$($D to-names-search)"; $D to-sv | grep -qx "brass letterbox"
python3 -c 'import json; m = lambda v: [{"month": x, "sv": v} for x in ("2026-09", "2026-10", "2026-11")]
print(json.dumps({"glass mailbox lid large": m(5000), "mail box glass lid": m(3000), "letterbox cover": [{"month": "2024-01", "sv": 30}] + m(0),
                  "post box cover": [{"month": "2026-11", "sv": 0}], "brass letterbox": m(900)}))' > $HOME/sv5.json
$D sv-apply $HOME/sv5.json > $HOME/o6
grep -qx "PICK glass mailbox lid search=glass mailbox lid large; mail box glass lid; letterbox cover" $HOME/o6   # 0 now, searched in 2024
grep -qx "PICK brass mailbox lid search=brass letterbox" $HOME/o6
test "$($D to-names-search | grep -c '^glass')" = 3; test "$($D to-names)" = "[]"
$D to-names-search | grep -qx "$(printf 'glass mailbox lid\tglass mailbox lid large\ta glass lid for a mailbox')"   # the page read gets what it is
printf '{"results":[{"pos":1,"asin":"glass1","title":"Glass lid","img":"https://img/g1.jpg"},{"pos":2,"asin":"G3","title":"Mail box glass lid"},{"pos":3,"asin":"Q","title":"Mailbox"}]}' > $HOME/n1.json
$D name-read "glass mailbox lid" "mail box glass lid" $HOME/n1.json "1,2" | grep -q "^NAME glass mailbox lid <- mail box glass lid competitors=2"
$D name-read "glass mailbox lid" "letterbox cover" $HOME/n1.json "2" >/dev/null                             # the same listing again
$D name-read "glass mailbox lid" "glass mailbox lid large" $HOME/n1.json "none" | grep -q "^PASS glass mailbox lid competitors=2 (phrase 1, 3 other names)"
$D seen "glass mailbox lid" | grep -q "'reason': 'sellers counted on 3 other names'"
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1])
assert c.execute("select img_url, img from phrases where phrase=?", ("glass mailbox lid",)).fetchone() == ("https://img/g1.jpg", None)' $HOME/amzhunter/data/amzhunter.db   # its first seller's photo
python3 -c 'import json; print(json.dumps({"results": [{"pos": i, "asin": "L%d" % i, "title": "Brass Letterbox %d" % i} for i in range(1, 21)]}))' > $HOME/n2.json
$D prefilter "brass letterbox" $HOME/n2.json | grep -q "^FAIL brass mailbox lid competitors=21 (phrase 1, 1 other names)"
$D seen "brass mailbox lid" | grep -q "'reason': '21 competitors; sellers counted on 1 other names'"   # 20 titles, no model
$D set-image "glass mailbox lid" ""; $D set-image "iron mailbox lid" ""
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("update phrases set sv_since=? where phrase=?", ("<2023-12", "glass mailbox lid"))
c.execute("insert into names(phrase,name,same,sv_avg) values(?,?,1,0)", ("glass mailbox lid", "lid nobody types")); c.commit()' $HOME/amzhunter/data/amzhunter.db   # Helium: 0 searches
$D report lid --json | python3 -c 'import json,sys; c = {x["caption"].split("\n")[0]: x for x in json.load(sys.stdin)[0]["cards"]}
n = c["<b>glass mailbox lid</b>"]["names"].split("\n")
assert n[1:4] == ["🔍 glass mailbox lid large — 5,000", "🔍 mail box glass lid — 3,000", "🔍 letterbox cover — 0"], n
assert "post box cover" not in c["<b>glass mailbox lid</b>"]["names"]   # Helium: nobody ever searched it
assert n[0] == "🔑 كلمات بتوصف المنتج نفسه:" and n[-1] == "🔍 = بائعينها اتعدّوا ضمن عدد البائعين", n
assert "عدد البائعين: 2" in c["<b>glass mailbox lid</b>"]["caption"]
cap = c["<b>glass mailbox lid</b>"]["caption"].split("\n")
assert "بدأ البحث عنه: من أكتر من 3 سنين" in cap and "كلمات تانية لنفس المنتج: 3 (تحت الكارت)" in cap, cap
assert "كلمات تانية لنفس المنتج: مفيش" in c["<b>iron mailbox lid</b>"]["caption"]
assert "nobody" not in c["<b>glass mailbox lid</b>"]["names"]
assert c["<b>glass mailbox lid</b>"]["web"] is False   # no photo at all is not a web photo
assert c["<b>iron mailbox lid</b>"]["names"] == ""   # only broader keywords: nothing to show'
# a phrase stuck on its names for a day is decided with what was read
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\ntin mailbox lid,900,1,10\n' > $HOME/c6.csv
$D import lid $HOME/c6.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
sed 's/glass/tin/g' $HOME/s-glass.json > $HOME/s-tin.json; printf 'tin mailbox lid\t%s\n' $HOME/s-tin.json > $HOME/b-tin.tsv
p=tin; one | $D serp-apply $HOME/b-tin.tsv --hold >/dev/null; one | $D serp-apply $HOME/b-tin.tsv --hold >/dev/null
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("update phrases set checked_at=? where phrase=?", ("2000-01-01", "tin mailbox lid")); c.commit()' $HOME/amzhunter/data/amzhunter.db
mkdir -p $HOME/amzhunter/state; echo $(( $(date +%s) - 3600 )) > $HOME/amzhunter/state/hunter-wait   # paused until an hour ago
$D report >/dev/null; $D seen "tin mailbox lid" | grep -q "'status': 'names'"                         # the reads just resumed
echo 0 > $HOME/amzhunter/state/hunter-wait
$D report >/dev/null; $D seen "tin mailbox lid" | grep -q "'status': 'pass', 'reason': 'no other name searched'"
# 2026-12-07 speed-up: title density 2+ and Cerebro competing 1000+ never reach the judge
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nwide mailbox flap,900,2,10\nbusy mailbox flap,900,0,">1,000"\n' > $HOME/c7.csv
$D import "mailbox flap" $HOME/c7.csv | grep -q "filtered=2 candidates=0"
$D seen "busy mailbox flap" | grep -q "competing products >= 1,000"
# the 3-month average (owner, 2026-12-07): a missing month counts 0, no chart = 0, the window ends at the newest month
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\npine mailbox lid,900,0,5\noak mailbox lid,2000,0,5\nelm mailbox lid,900,0,5\n' > $HOME/c8.csv
$D import "mailbox lid" $HOME/c8.csv >/dev/null
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
$D to-check 100 | grep -q "mailbox lid" && exit 1                    # no Amazon check before the average
$D to-sv | grep -qx "pine mailbox lid"
echo '{"pine mailbox lid":[{"month":"2026-08","sv":9000},{"month":"2026-09","sv":800},{"month":"2026-10","sv":900},{"month":"2026-11","sv":1000}],
"oak mailbox lid":[{"month":"2026-10","sv":400},{"month":"2026-11","sv":2000}],"elm mailbox lid":[]}' > $HOME/sv8.json
$D sv-apply $HOME/sv8.json | grep -q "SV keywords=3 filtered=2"
$D seen "oak mailbox lid" | grep -q "'reason': 'average search volume 800 over 3 months (0, 400, 2000) <= 800'"
$D seen "elm mailbox lid" | grep -q "(no chart)"
$D to-check 100 | grep -qx "pine mailbox lid"; $D to-sv | grep -qE "^(pine|oak|elm) mailbox lid$" && exit 1
$D seen "pine mailbox lid" | grep -q "'sv_avg': 900, 'sv_months': '800, 900, 1000', 'sv_since': '2026-08'"   # first month with searches
$D stats
echo ALL OK
