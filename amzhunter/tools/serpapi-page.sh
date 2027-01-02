#!/bin/bash
# serpapi-page.sh "<phrase>" <out.json> -> SERP <json> organic=<n> ...: Amazon US page 1 from SerpApi, no browser (owner, 2027-01-02).
# tools/fetch_page1.py is Abdallah Hesham's script, used as he wrote it; this file turns its result into the bot's
# own page JSON. The key: SERPAPI_KEY in the environment, or one line SERPAPI_KEY=... in ~/amzhunter/.secrets/serpapi.env (chmod 600).
# Exit 1 (no key, uses spent, photos missing) = amazon-serp.sh opens the page in the browser.
A=$HOME/amzhunter; T=$A/tools; W=$A/serpapi; slug=$(basename "$2" .json)
if [ -z "${SERPAPI_KEY:-}" ]; then SERPAPI_KEY=$(sed -n 's/^SERPAPI_KEY=//p' "$A/.secrets/serpapi.env" 2>/dev/null | tr -d "\"'\r "); fi
[ -n "$SERPAPI_KEY" ] || { echo "no SERPAPI_KEY"; exit 1; }; export SERPAPI_KEY
py=$(ls -t "$HOME"/.hermes/installs/*/environments/*/venv/bin/python3 2>/dev/null | head -1)   # Hermes' python has Pillow (the photo sheet)
[ -n "$py" ] || py=python3
mkdir -p "$W" && cd "$W" || exit 1
rm -rf "runs/$slug"
"$py" "$T/fetch_page1.py" "$1" || exit 1
"$py" -I - "runs/$slug" "$2" "$1" <<'PY'
import datetime, json, os, shutil, sys
run, out, phrase = sys.argv[1:]
d = json.load(open(run + "/results.json")); org = d["organic"]
if not org or not os.path.exists(run + "/sheet.jpg"):
    sys.exit("no organic results or no image sheet")
if sum(1 for r in org if not r["image"]) > len(org) // 5:
    sys.exit("more than a fifth of the product photos did not download")
shots = os.path.expanduser("~/amzhunter/serp/shots"); os.makedirs(shots, exist_ok=True)
shot = "%s/%s-sheet.jpg" % (shots, os.path.basename(out)[:-5]); shutil.move(run + "/sheet.jpg", shot)
res = [{"pos": r["n"], "asin": r["asin"], "title": r["title"] or "", "sponsored": False, "reviews": r["reviews"], "img": None,
        "price": "$%.2f" % r["price"] if r["price"] else None} for r in org]
raw = {x.get("asin"): x.get("thumbnail") for x in json.load(open(run + "/raw.json")).get("organic_results", [])}
for r in res: r["img"] = raw.get(r["asin"])
json.dump({"phrase": phrase, "deliver_to": "New York 10001", "source": "serpapi", "url": "https://www.amazon.com/s?k=" + phrase.replace(" ", "+"),
           "checked_at": datetime.datetime.now(datetime.timezone.utc).isoformat(), "results": res, "shots": [shot]}, open(out, "w"), indent=2)
shutil.rmtree(run)
print("SERP %s organic=%d sponsored=%d deliver_to=New York 10001 shots=1 bot=0 source=serpapi" % (out, len(res), d["sponsored_removed"]))
PY
