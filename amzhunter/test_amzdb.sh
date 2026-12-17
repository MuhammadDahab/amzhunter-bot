#!/bin/bash
# smoke test: full pipeline on a temp DB
set -e
export HOME=$(mktemp -d)
D="python3 -I $PWD/amzdb.py"
# the judge-approved phrases' search volume average (owner, 2026-12-10) = their Cerebro number here; tested at the end
fill() { python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
c.execute('UPDATE phrases SET sv_avg=sv WHERE sv_avg IS NULL AND status IN (\'new\', \'ok\')'); c.commit()"; }
cat > $HOME/c.csv <<'CSV'
Keyword Phrase,ABA Total Click Share,Keyword Sales,Cerebro IQ Score,Search Volume,Search Volume Trend,Competing Products,CPR,Title Density
coffee mug,x,"1,627","1,438","143,755",14%,">100,000",200,14
cow tumbler,x,13,430,859,16%,">2,000",11,15
cow tea kettle,x,0,"1,858",394,42%,212,8,0
locking birdhouse post mount,x,210,900,"1,240",5%,300,8,1
birdhouse,x,500,900,"30,000",5%,300,8,3
stanley birdhouse,x,20,900,"2,000",5%,300,8,0
birdhouse flag,x,-,-,-,-,-,-,-
CSV
$D seed birdhouse jar
test "$($D next-niche)" = "birdhouse"
test -z "$($D next-niche)"            # one at a time
$D requeue birdhouse | grep -q "^requeued birdhouse"; test "$($D next-niche)" = "birdhouse"   # no search made: back, no attempt
$D import birdhouse $HOME/c.csv | tee /dev/stderr | grep -q "candidates=2"
fill
$D to-judge | grep -q "locking birdhouse post mount"
echo '{"items":[{"phrase":"locking birdhouse post mount","ok":true,"reason":"product","niche":"birdhouse posts"},{"phrase":"x","ok":true,"reason":"","niche":"big red birdhouse post"},{"phrase":"stanley birdhouse","ok":false,"reason":"brand","niche":"Birdhouse"}]}' | $D judge - | grep -q "ok=1 rejected=1 new_niches=1"
fill
$D seen "birdhouse posts" | grep -q "niche: queued"   # mined from the judge; "birdhouse" was a duplicate
# a model that "fixes" a broken Cerebro letter still gets its verdict saved (else the phrase is asked again every run)
python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
c.execute(\"INSERT INTO phrases(phrase, niche, status) VALUES ('acordion para nin\u0308os', 'birdhouse', 'new')\"); c.commit()"
echo '{"items":[{"phrase":"acordion para ni\u00f1os","ok":false,"reason":"spanish","niche":""}]}' | $D judge - | grep -q "ok=0 rejected=1"
python3 -c "import os,sqlite3; c = sqlite3.connect(os.path.expanduser('~/amzhunter/data/amzhunter.db'))
assert c.execute(\"SELECT status FROM phrases WHERE phrase LIKE 'acordion%'\").fetchone()[0] == 'rejected'"
test "$($D to-check)" = "locking birdhouse post mount"
test -z "$($D report)"                # still waiting on nothing? no: all judged/checked? -> ok left
cat > $HOME/s.json <<'J'
{"results":[{"pos":1,"title":"Locking Birdhouse Post Mount Kit","sponsored":true},{"pos":2,"title":"Heavy Duty Locking Birdhouse with Post Mount","sponsored":false,"reviews":120,"price":"$10.00"},{"pos":3,"title":"Birdhouse Post","sponsored":false,"price":"$99.00"},{"pos":4,"title":"Rural birdhouse locking post-mount","sponsored":false,"price":"$500.00"}]}
J
$D titles $HOME/s.json | head -2
$D serp "locking birdhouse post mount" $HOME/s.json "2,4" | tee /dev/stderr | grep -q "PASS .*competitors=2 title_hits=2 organic=3"
test -z "$($D report)"                # the passing phrase has no photo yet
test "$($D need-image)" = "$(printf 'locking birdhouse post mount\t')"
$D set-image "locking birdhouse post mount" ""
test -z "$($D need-image)"
$D report | tee /dev/stderr | grep -q "<b>locking birdhouse post mount</b>"
$D report birdhouse | grep -q "^متوسط السيرش فوليوم: 1,240$"
$D report birdhouse | grep -q "^متوسط السعر: 255.00 دولار$"
# fba_fee: the script adds the 15% referral fee; the under-$15 rule sees the real average price
cat > $HOME/c2.csv <<'CSV'
Keyword Phrase,Search Volume,Title Density,Competing Products
silicone birdhouse cover,900,1,100
rubber birdhouse cover,900,1,100
steel birdhouse cover,900,1,100
foam birdhouse cover,900,1,100
CSV
$D seed cover >/dev/null; $D import cover $HOME/c2.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
printf '{"results":[{"pos":1,"title":"Silicone birdhouse cover","price":"$10.00"},{"pos":2,"title":"Birdhouse cover","price":"$12.00"}]}' > $HOME/s2.json
printf 'silicone birdhouse cover\t%s\n' $HOME/s2.json > $HOME/b2.tsv
echo '{"items":[{"phrase":"silicone birdhouse cover","positions":[1,2],"image_pos":1,"price":30,"unit_cost":1,"shipping":1,"fba_fee":3,"weight_kg":0.2}]}' |
  $D serp-apply $HOME/b2.tsv | grep -q "^FAIL silicone birdhouse cover .*price \$11.00 under"   # 2 competitors under $15
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); assert c.execute("select fees from phrases where phrase=?", ("silicone birdhouse cover",)).fetchone()[0] == 4.65' $HOME/amzhunter/data/amzhunter.db   # 3 + 15% of 11
# a would-be pass read with --hold waits as 'check'; its second read counts every position either read picked
printf '{"results":[{"pos":1,"title":"A","price":"$20.00"},{"pos":2,"title":"B","price":"$20.00"},{"pos":3,"title":"C","price":"$20.00"}]}' > $HOME/s4.json
printf 'steel birdhouse cover\t%s\n' $HOME/s4.json > $HOME/b4.tsv
it() { echo "{\"items\":[{\"phrase\":\"steel birdhouse cover\",\"positions\":[$1],\"image_pos\":1,\"price\":20,\"unit_cost\":3,\"fba_fee\":3,\"weight_kg\":0.3,\"size_cm\":[10,10,5]}]}"; }
it 1,2 | $D serp-apply $HOME/b4.tsv --hold | grep -q "^CHECK steel birdhouse cover competitors=2"
test "$($D to-recheck)" = "$(printf 'steel birdhouse cover\t%s' $HOME/s4.json)"
it 2,3 | $D serp-apply $HOME/b4.tsv --hold | grep -q "^FAIL steel birdhouse cover competitors=3 .*search volume 900 under"
test -z "$($D to-recheck)"
# 8+ titles with the whole phrase are 8+ competitors, whatever the model counted (it said 3 on a page of 45);
# fewer such titles leave the model's count alone (accessories and keyword stuffing carry the words too)
python3 -c 'import json; print(json.dumps({"results": [{"pos": i, "title": "Rubber Birdhouse Cover %d" % i, "price": "$20.00"} for i in range(1, 9)]
  + [{"pos": 9, "title": "Foam birdhouse cover"}, {"pos": 10, "title": "Foam birdhouse cover kit"}]}))' > $HOME/s3.json
printf 'rubber birdhouse cover\t%s\nfoam birdhouse cover\t%s\n' $HOME/s3.json $HOME/s3.json > $HOME/b3.tsv
item='"image_pos":1,"price":20,"unit_cost":3,"fba_fee":3,"weight_kg":0.5'
echo "{\"items\":[{\"phrase\":\"rubber birdhouse cover\",\"positions\":[],$item,\"size_cm\":[10,10,5]},
  {\"phrase\":\"foam birdhouse cover\",\"positions\":[9],$item,\"size_cm\":[30,30,10]}]}" | $D serp-apply $HOME/b3.tsv > $HOME/o3
grep -q "^FAIL rubber birdhouse cover competitors=8 .*(8 competitors)" $HOME/o3
grep -q "^FAIL foam birdhouse cover competitors=1 .*shipping \$5.40 is over 20% of the price \$20.00 (ships as 1.8 kg)" $HOME/o3   # 30x30x10 cm / 5000
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); assert c.execute("select ship_cost, ship_kg, positions from phrases where phrase=?", ("foam birdhouse cover",)).fetchone() == (5.4, 1.8, "9")' $HOME/amzhunter/data/amzhunter.db
# title prefilter: 7 matching organic titles (more than MAX_COMPETITORS) = fail with no model; 6 = goes to the model
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "title": "Tin jar 1 pack, style %d" % i} for i in range(1, int(sys.argv[1]) + 1)]}))' 7 > $HOME/t20.json
python3 -c 'import json,sys; print(json.dumps({"results": [{"pos": i, "title": "Tin jar 1 pack, style %d" % i} for i in range(1, int(sys.argv[1]) + 1)]}))' 6 > $HOME/t19.json
test -z "$($D report)"                # reported once only
$D review-fail "locking birdhouse post mount" "photo is a birdhouse, not a mount" | grep -q "^review-failed"
$D report birdhouse | grep -q "locking birdhouse post mount" && exit 1
test "$($D next-niche)" = "jar"       # seeds before mined
# cap: 22 approved phrases in one niche -> only the CHECK_PER_NICHE (20) lowest Cerebro competition get checked
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 22); do echo "tin jar $i,900,1,$((i*40))"; done; } > $HOME/k.csv
$D import jar $HOME/k.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
test "$($D to-check 1)" = "tin jar 1"  # lowest competition first
$D seen "tin jar 22" | grep -q "'status': 'skip'"
$D seen "tin jar 21" | grep -q "'status': 'skip'"
$D seen "tin jar 20" | grep -q "'status': 'ok'"
# judge cap: a broad niche keeps only JUDGE_PER_NICHE (150) lowest-competition phrases for the judge
{ echo "Keyword Phrase,Search Volume,Title Density,Competing Products"; for i in $(seq 1 160); do echo "steel whisk $i,900,1,$((1000-i))"; done; } > $HOME/m.csv
$D seed whisk >/dev/null
$D import whisk $HOME/m.csv | grep -q "candidates=160 skipped=10"
$D seen "steel whisk 1" | grep -q "not judged: Cerebro competing 999"
$D seen "steel whisk 160" | grep -q "'status': 'new'"
$D seen "birdhouse posts" | grep -q "niche: queued"       # judge niches only; passing phrases are not niches
$D seen "big red birdhouse post" | grep -q "niche: no"     # more than 2 words is never a niche
$D drop "birdhouse posts" | grep -q "^dropped"
$D report "birdhouse" | grep -q "birdhouse posts" && exit 1   # the report has no niche list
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
big = dict(price=300, unit_cost=40, shipping=10, amazon_fees=60)   # owner 2026-12-10: nothing above $300
assert v(0, big) == ("pass", "") and v(0, dict(big, price=300.5)) == ("fail", "price $300.50 over $300")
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
$D prefilter "tin jar 1" $HOME/t19.json | grep -q . && exit 1
$D prefilter "tin jar 1" $HOME/t20.json | grep -q "^FAIL tin jar 1 title_hits=7"
$D seen "tin jar 1" | grep -q "'status': 'fail'"
python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from amzdb import norm; assert norm("\ufffcJar  Opener\u200b") == "jar opener"' "$PWD"
# other names (owner, 2026-12-06): after its second read a would-be winner waits as 'names'; the sellers of the top
# other names its product sells under (picked from the competitors' reverse-ASIN keywords) count too, by ASIN
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nglass birdhouse lid,900,1,10\nbrass birdhouse lid,900,1,10\niron birdhouse lid,900,1,10\n' > $HOME/c5.csv
$D seed lid >/dev/null; $D import lid $HOME/c5.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
for p in glass brass iron; do
  printf '{"results":[{"pos":1,"asin":"%s1","title":"%s birdhouse lid","price":"$20.00"},{"pos":2,"asin":"Z2","title":"Birdhouse post"}]}' $p $p > $HOME/s-$p.json
  printf '%s birdhouse lid\t%s\n' $p $HOME/s-$p.json > $HOME/b-$p.tsv
  one() { echo "{\"items\":[{\"phrase\":\"$p birdhouse lid\",\"positions\":[1],\"image_pos\":1,\"price\":20,\"unit_cost\":3,\"fba_fee\":3,\"weight_kg\":0.3,\"size_cm\":[10,10,5]}]}"; }
  one | $D serp-apply $HOME/b-$p.tsv --hold | grep -q "^CHECK"
  one | $D serp-apply $HOME/b-$p.tsv --hold | grep -q "^NAMES $p birdhouse lid competitors=1"
done
$D to-asin | grep -qx "$(printf 'glass birdhouse lid\tglass1')"
printf 'Keyword Phrase,Search Volume,Cerebro IQ Score\nglass birdhouse lid,900,1\nglass birdhouse lid large,"5,000",1\nbird house glass lid,"3,000",1\nnestbox cover,2000,1\nbird box cover,1500,1\nbirdhouse,90000,1\ntiny glass lid,50,1\n' > $HOME/r5.csv
$D asin-import "glass birdhouse lid" $HOME/r5.csv; $D asin-import "brass birdhouse lid" ""; $D asin-import "iron birdhouse lid" ""
test "$($D to-names)" = "[]"   # three words: it waits for Amazon's suggestions too (owner, 2026-12-08)
$D to-suggest | grep -qx "$(printf 'glass birdhouse lid\tbirdhouse lid')"
echo '["Birdhouse Lid Cover", "glass birdhouse lid"]' | $D suggest-apply "glass birdhouse lid" -
for p in brass iron; do echo '[]' | $D suggest-apply "$p birdhouse lid" -; done; test -z "$($D to-suggest)"
$D to-names | python3 -c 'import json,sys; d = {x["phrase"]: x for x in json.load(sys.stdin)}; g = d["glass birdhouse lid"]
assert g["titles"] == ["glass birdhouse lid"] and g["keywords"][0] == ["birdhouse", 90000], g
assert ["tiny glass lid", 50] in g["keywords"] and "glass birdhouse lid" not in [k for k, v in g["keywords"]]   # any search / never itself
assert ["birdhouse lid cover", None] in g["keywords"], g   # Amazon suggestions have no number
assert "glass birdhouse lid" in [k for k, v in d["brass birdhouse lid"]["keywords"]]   # no reverse ASIN: our own Cerebro rows'
echo '{"items":[{"phrase":"glass birdhouse lid","what":"a glass lid for a birdhouse","names":["glass birdhouse lid large","bird house glass lid","nestbox cover","bird box cover","Nestbox  Covers","glass birdhouse lid"]},
  {"phrase":"brass birdhouse lid","same":["brass nestbox"],"related":["birdhouse","brass nestbox"]},{"phrase":"iron birdhouse lid","related":["iron lid"]}]}' | $D names-apply - > $HOME/o5
grep -qx "NAMES brass birdhouse lid same=1" $HOME/o5   # an old "related" list is ignored
grep -qx "NAMES glass birdhouse lid same=4" $HOME/o5
grep -q "^PASS iron birdhouse lid competitors=1 (phrase 1, 0 other names)" $HOME/o5                            # nothing to search
# every name gets its Helium history first: any search keeps it, and the highest averages go to Amazon (owner, 2026-12-08)
test -z "$($D to-names-search)"; $D to-sv | grep -qx "brass nestbox"
python3 -c 'import json; m = lambda v: [{"month": x, "sv": v} for x in ("2026-09", "2026-10", "2026-11")]
print(json.dumps({"glass birdhouse lid large": m(5000), "bird house glass lid": m(3000), "nestbox cover": [{"month": "2024-01", "sv": 30}] + m(0),
                  "bird box cover": [{"month": "2026-11", "sv": 0}], "brass nestbox": m(900)}))' > $HOME/sv5.json
$D sv-apply $HOME/sv5.json > $HOME/o6
grep -qx "PICK glass birdhouse lid search=glass birdhouse lid large; bird house glass lid; nestbox cover" $HOME/o6   # 0 now, searched in 2024
grep -qx "PICK brass birdhouse lid search=brass nestbox" $HOME/o6
test "$($D to-names-search | grep -c '^glass')" = 3; test "$($D to-names)" = "[]"
$D to-names-search | grep -qx "$(printf 'glass birdhouse lid\tglass birdhouse lid large\ta glass lid for a birdhouse')"   # the page read gets what it is
printf '{"results":[{"pos":1,"asin":"glass1","title":"Glass lid","img":"https://img/g1.jpg"},{"pos":2,"asin":"G3","title":"Mail box glass lid"},{"pos":3,"asin":"Q","title":"Birdhouse"}]}' > $HOME/n1.json
$D name-read "glass birdhouse lid" "bird house glass lid" $HOME/n1.json "1,2" | grep -q "^NAME glass birdhouse lid <- bird house glass lid competitors=2"
$D name-read "glass birdhouse lid" "nestbox cover" $HOME/n1.json "2" >/dev/null                             # the same listing again
$D name-read "glass birdhouse lid" "glass birdhouse lid large" $HOME/n1.json "none" | grep -q "^PASS glass birdhouse lid competitors=2 (phrase 1, 3 other names)"
$D seen "glass birdhouse lid" | grep -q "'reason': 'sellers counted on 3 other names'"
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1])
assert c.execute("select img_url, img from phrases where phrase=?", ("glass birdhouse lid",)).fetchone() == ("https://img/g1.jpg", None)' $HOME/amzhunter/data/amzhunter.db   # its first seller's photo
python3 -c 'import json; print(json.dumps({"results": [{"pos": i, "asin": "L%d" % i, "title": "Brass Nestbox %d" % i} for i in range(1, 21)]}))' > $HOME/n2.json
$D prefilter "brass nestbox" $HOME/n2.json | grep -q "^FAIL brass birdhouse lid competitors=21 (phrase 1, 1 other names)"
$D seen "brass birdhouse lid" | grep -q "'reason': '21 competitors; sellers counted on 1 other names'"   # 20 titles, no model
$D set-image "glass birdhouse lid" ""; $D set-image "iron birdhouse lid" ""
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("update phrases set sv_since=? where phrase=?", ("<2023-12", "glass birdhouse lid"))
c.execute("insert into names(phrase,name,same,sv_avg) values(?,?,1,0)", ("glass birdhouse lid", "lid nobody types")); c.commit()' $HOME/amzhunter/data/amzhunter.db   # Helium: 0 searches
$D report lid --json | python3 -c 'import json,sys; c = {x["caption"].split("\n")[0]: x for x in json.load(sys.stdin)[0]["cards"]}
n = c["<b>glass birdhouse lid</b>"]["names"].split("\n")
assert n[1:4] == ["🔍 glass birdhouse lid large — 5,000", "🔍 bird house glass lid — 3,000", "🔍 nestbox cover — 0"], n
assert "bird box cover" not in c["<b>glass birdhouse lid</b>"]["names"]   # Helium: nobody ever searched it
assert n[0] == "🔑 كلمات بتوصف المنتج نفسه:" and n[-1] == "🔍 = بائعينها اتعدّوا ضمن عدد البائعين", n
assert "عدد البائعين: 2" in c["<b>glass birdhouse lid</b>"]["caption"]
cap = c["<b>glass birdhouse lid</b>"]["caption"].split("\n")
assert "بدأ البحث عنه: من أكتر من 3 سنين" in cap and "كلمات تانية لنفس المنتج: 3 (تحت الكارت)" in cap, cap
assert "كلمات تانية لنفس المنتج: مفيش" in c["<b>iron birdhouse lid</b>"]["caption"]
assert "nobody" not in c["<b>glass birdhouse lid</b>"]["names"]
assert c["<b>glass birdhouse lid</b>"]["web"] is False   # no photo at all is not a web photo
assert c["<b>iron birdhouse lid</b>"]["names"] == ""   # only broader keywords: nothing to show'
# a phrase stuck on its names for a day is decided with what was read
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\ntin birdhouse lid,900,1,10\n' > $HOME/c6.csv
$D import lid $HOME/c6.csv >/dev/null
fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
sed 's/glass/tin/g' $HOME/s-glass.json > $HOME/s-tin.json; printf 'tin birdhouse lid\t%s\n' $HOME/s-tin.json > $HOME/b-tin.tsv
p=tin; one | $D serp-apply $HOME/b-tin.tsv --hold >/dev/null; one | $D serp-apply $HOME/b-tin.tsv --hold >/dev/null
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("update phrases set checked_at=? where phrase=?", ("2000-01-01", "tin birdhouse lid")); c.commit()' $HOME/amzhunter/data/amzhunter.db
mkdir -p $HOME/amzhunter/state; echo $(( $(date +%s) - 3600 )) > $HOME/amzhunter/state/hunter-wait   # paused until an hour ago
$D report >/dev/null; $D seen "tin birdhouse lid" | grep -q "'status': 'names'"                         # the reads just resumed
echo 0 > $HOME/amzhunter/state/hunter-wait
$D report >/dev/null; $D seen "tin birdhouse lid" | grep -q "'status': 'pass', 'reason': 'no other name searched'"
# 2026-12-07 speed-up: title density 2+ and Cerebro competing 1000+ never reach the judge
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nwide birdhouse flap,900,2,10\nbusy birdhouse flap,900,0,">1,000"\n' > $HOME/c7.csv
$D import "birdhouse flap" $HOME/c7.csv | grep -q "filtered=2 candidates=0"
$D seen "busy birdhouse flap" | grep -q "competing products >= 1,000"
# the search volume average (owner, 2026-12-10): since the first month with searches; searched for more than a year and
# 6+ months into this year = this year's average alone; one or two big months a year and near zero the rest = seasonal
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\npine birdhouse lid,900,0,5\noak birdhouse lid,2000,0,5\nelm birdhouse lid,900,0,5\nfir birdhouse lid,900,0,5\n' > $HOME/c8.csv
$D import "birdhouse lid" $HOME/c8.csv >/dev/null
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
$D to-check 100 | grep -q "birdhouse lid" && exit 1                    # no Amazon check before the average
$D to-sv | grep -qx "pine birdhouse lid"
python3 -c 'import json
ms = lambda a, b: ["%d-%02d" % (y, m) for y in range(a, b + 1) for m in range(1, 13)]
fir = {m: 300 for m in ms(2025, 2026)[:23]}; fir["2025-12"] = 20000; fir["2026-11"] = 15000
print(json.dumps({"pine birdhouse lid": [{"month": m, "sv": v} for m, v in (("2026-08", 9000), ("2026-09", 800), ("2026-10", 900), ("2026-11", 1000))],
                  "oak birdhouse lid": [{"month": m, "sv": 3000 if m < "2026" else 500} for m in ms(2024, 2026)[:35]],
                  "fir birdhouse lid": [{"month": m, "sv": v} for m, v in fir.items()], "elm birdhouse lid": []}))' > $HOME/sv8.json
$D sv-apply $HOME/sv8.json | grep -q "SV keywords=4 filtered=2"
$D seen "pine birdhouse lid" | grep -q "'sv_avg': 2925, 'sv_all': 2925, 'sv_year': None, 'sv_since': '2026-08', 'seasonal': 0"   # under a year
$D seen "oak birdhouse lid" | grep -q "'reason': 'search volume 500 (2026 average) <= 800', 'niche': 'birdhouse lid', 'sv_avg': 500, 'sv_all': 2214, 'sv_year': 500"
$D seen "fir birdhouse lid" | grep -q "'sv_avg': 1636, 'sv_all': 1796, 'sv_year': 1636, 'sv_since': '2025-01', 'seasonal': 1"
$D seen "elm birdhouse lid" | grep -q "(no chart)"
$D to-check 100 | grep -qx "pine birdhouse lid"; $D to-sv | grep -qE "^(pine|oak|elm|fir) birdhouse lid$" && exit 1
python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from amzdb import sv_lines
r = dict(sv=900, sv_avg=1636, sv_all=1796, sv_year=1636)
assert sv_lines(r) == ["متوسط السيرش فوليوم السنة دي: 1,636", "متوسط السيرش فوليوم من أول ما بدأ: 1,796"]
assert sv_lines(dict(r, sv_year=None)) == ["متوسط السيرش فوليوم من أول ما بدأ: 1,796"]' $PWD
# two phrases of one niche with the same product photo are one product (2026-12-17): the later one is an other name
# of the first, its sellers counted there, and makes no card of its own
printf 'Keyword Phrase,Search Volume,Title Density,Competing Products\nfart ring box,900,1,10\nfarting ring box,950,1,10\n' > $HOME/c9.csv
$D seed "ring box" >/dev/null; $D import "ring box" $HOME/c9.csv >/dev/null; fill
$D to-judge | python3 -c 'import sys,json; print(json.dumps({"items":[{"phrase":p,"ok":True,"reason":"","niche":""} for p in json.load(sys.stdin)]}))' | $D judge - >/dev/null
fill
printf '{"results":[{"pos":1,"asin":"R1","title":"Fart ring box","price":"$20.00","img":"http://x/r1.jpg"},{"pos":2,"asin":"R2","title":"Ring box prank","price":"$22.00","img":"http://x/r2.jpg"}]}' > $HOME/s-ring.json
for p in "fart ring box" "farting ring box"; do
  printf '%s\t%s\n' "$p" $HOME/s-ring.json > $HOME/b-ring.tsv
  ring() { echo "{\"items\":[{\"phrase\":\"$p\",\"positions\":[1,2],\"image_pos\":1,\"price\":20,\"unit_cost\":3,\"fba_fee\":3,\"weight_kg\":0.3,\"size_cm\":[10,10,5]}]}"; }
  ring | $D serp-apply $HOME/b-ring.tsv --hold | grep -q "^CHECK"; ring | $D serp-apply $HOME/b-ring.tsv --hold > $HOME/o9
done
grep -q "^TWIN farting ring box = fart ring box" $HOME/o9
$D seen "farting ring box" | grep -q "'status': 'fail', 'reason': 'same product as fart ring box'"
$D seen "fart ring box" | grep -q "'status': 'names'"
python3 -c 'import os,sqlite3,json; c=sqlite3.connect(os.path.expanduser("~/amzhunter/data/amzhunter.db"))
r=c.execute("SELECT search, asins, sv_avg FROM names WHERE phrase=? AND name=?", ("fart ring box", "farting ring box")).fetchone()
assert r[0] == 1 and json.loads(r[1]) == ["R1", "R2"] and r[2] == 950, r'
# Claude's weekly limit names a day "at" a time: read it, not the 1-hour default (2026-12-17)
python3 -I -c 'import ast, datetime, re, sys, time
f = [n for n in ast.parse(open(sys.argv[1]).read()).body if getattr(n, "name", "") == "claude_reset_seconds"][0]
ns = {"re": re, "time": time, "datetime": datetime}; exec(compile(ast.Module([f], []), "amz-ask", "exec"), ns)
r = ns["claude_reset_seconds"]
assert r("You have hit your weekly limit · resets Dec 19 at 12am (Africa/Cairo)") > 3600
assert r("resets Dec 9, 3am") > 3600 and r("no time here") == 3600' $PWD/tools/amz-ask.py
$D stats
echo ALL OK
