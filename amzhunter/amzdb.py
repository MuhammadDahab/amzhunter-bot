#!/usr/bin/env python3
"""amzhunter keyword database (stdlib only, Python 3.9+).

Every niche and phrase ever seen lives in one SQLite file, so nothing is searched twice.
Phrase life cycle:
  filtered  numbers fail the rules (kept so it is never looked at again)
  new       passed the numbers, waiting for the Claude judge
  ok        judge approved (one specific product, no brand/IP), waiting for the Amazon check
  rejected  judge refused (reason saved)
  check     the first vision read would pass it: waiting for a second, independent read (the union of both counts)
  names     the second read would pass it: the other keywords its product sells under (Cerebro reverse ASIN of the
            competitors + their titles, picked by the model) are collected and the top NAMES_SEARCH searched on
            Amazon; the seller count is then the union (by ASIN) of every page (owner, 2026-12-06)
  pass/fail Amazon US check done; pass = at most FEW_COMPETITORS real competitors, or up to MAX_COMPETITORS
            when the search volume is at least SV_FOR_MORE
  skip      approved but not sent to Amazon: the niche already has CHECK_PER_NICHE phrases with lower
            Cerebro competition (kept so it is never looked at again)
The judge also names each phrase's product (one word or one compound noun); new ones become mined niches.
Niche life cycle: queued -> pulling -> pulled -> reported (or failed after 3 tries).

Usage: amzdb.py <command> ...   (run without arguments for the list)
"""
import csv
import datetime
import itertools
import json
import math
import os
import re
import sqlite3
import sys
import unicodedata

DB = os.path.expanduser("~/amzhunter/data/amzhunter.db")

# The owner's rules (2026-12-02). Change them here only.
SV_MIN = 800            # keep Search Volume > 800
SV_MAX = 40000          # drop Search Volume > 40,000
TD_MAX = 2              # keep Title Density < 2. Was < 10 (owner, 2026-12-02); cut 2026-12-07 to speed the search up
                        # since the strict count (2026-12-05) 241 Amazon checks at 2-9 gave 0 winners
COMPETING_MAX = 1000    # keep Cerebro "Competing Products" < 1000: no winner ever came from 1000+ (61 checks, 2026-12-07)
MIN_WORDS = 2           # a phrase, not a single word
MAX_COMPETITORS = 6     # Amazon US page-1 organic listings that ARE this product; more is always out (owner, 2026-12-06)
FEW_COMPETITORS = 2     # up to this many pass at any search volume; more need SV_FOR_MORE (owner, 2026-12-06)
SV_FOR_MORE = 10000
CHART_MONTHS = 36       # Helium's search volume chart covers 36 months: searched since its first month = older
# Search volume (owner, 2026-12-10; was the last 3 months since 2026-12-07) = the average of Helium's monthly chart from the
# first month people searched it, never Cerebro's 30-day number as is; a month with no data counts 0. A keyword searched
# for more than a year, once this calendar year has YEAR_MONTHS_MIN months, is ruled on this year's average alone.
YEAR_MONTHS_MIN = 6     # "more than 5 months" (owner)
SEASON_REST_MAX = 0.10  # seasonal from the chart (owner, 2026-12-10: one or two very high months a year, near zero the rest):
                        # the other 10 of the last 12 months average at most this share of the 2 highest; a calibration knob
TITLE_FAIL_MIN = MAX_COMPETITORS + 1   # this many page-1 organic titles with every word of the phrase = fail with no
                        # vision model: the count is never below them (rule of 2026-12-05), so a read cannot save it.
                        # At 20 (until 2026-12-06) 87 of 332 pages still went to the model for a sure fail.
BACKLOG_MAX = 40        # don't pull a new niche while this many phrases still wait
CHECK_PER_NICHE = 20    # Amazon checks per niche (lowest Cerebro "Competing Products" first), then move on
NICHE_MAX_WORDS = 2     # the owner: a niche is one word, or one compound noun ("shower caddy", "bean bag")
JUDGE_PER_NICHE = 150  # phrases per niche sent to the judge (lowest Cerebro competition); a broad niche
                        # like "can" passes 2,000+ and would hold the queue for a day
STALE_HOURS = 3         # a niche stuck in "pulling" this long goes back to the queue
SALES_FULL = 150        # Keyword Sales that earns the full sales points in the score
# 2026-12-03: the vision model reads the Amazon page and estimates these; amzdb applies the owner's rules.
SHIP_SHARE_MAX = 0.20   # shipping (the larger of real and size weight x SHIP_USD_PER_KG) at most this share of the price.
                        # The owner (2026-12-08): weight matters only because it raises the shipping cost, the larger of
                        # real and size weight; a fixed 1 kg cap (2026-12-05) dropped a $90 product at 1.1 kg
DIM_DIVISOR = 5000      # size weight kg = L x W x H cm / 5000, the divisor Amazon and air freight use
SHIP_USD_PER_KG = 3.0   # China -> Amazon US warehouse per shipping kg (sea + duty); a calibration knob
PRICE_MAX = 300         # never a product that sells above this: too costly to make (owner, 2026-12-10)
PRICE_MIN = 15          # below this the product passes only in the two cases below
CHEAP_COST_MAX = 7      # price < $15 and no competitor: unit cost + shipping + Amazon fees at most this
CHEAP_PROFIT_MIN = 7    # price < $15 and one competitor: profit must be above this
# Other names (owner, 2026-12-06): a product also sells under other keywords, so a would-be winner's seller count is the
# union (by ASIN) of the page-1 competitors of the phrase and of its top other names; the names go to Telegram too.
NAMES_SEARCH = 3        # other names searched on Amazon per would-be winner, highest search volume first
NAMES_MIN_SV = 1        # any search at all: the number does not matter, only that people search it (owner, 2026-12-08)
NAMES_OFFER = 200       # at most this many reverse-ASIN rows go to the model (highest search volume first)
NAMES_SHOW = 40         # names listed under a winner's card
NAMES_STALE_HOURS = 24  # a phrase still waiting on its names this long (after the hunter's last pause) is decided
                        # with the pages read so far

SCHEMA = """
CREATE TABLE IF NOT EXISTS niches(
  name TEXT PRIMARY KEY, parent TEXT, source TEXT, priority REAL DEFAULT 0,
  status TEXT DEFAULT 'queued', attempts INTEGER DEFAULT 0, note TEXT,
  total_rows INTEGER, candidates INTEGER,
  added_at TEXT, pulled_at TEXT, reported_at TEXT);
CREATE TABLE IF NOT EXISTS phrases(
  phrase TEXT PRIMARY KEY, niche TEXT, status TEXT, reason TEXT,
  sv INTEGER, td INTEGER, sales INTEGER, cpr INTEGER, competing INTEGER, iq INTEGER,
  organic INTEGER, title_hits INTEGER, product_hits INTEGER, score REAL, serp_file TEXT,
  added_at TEXT, judged_at TEXT, checked_at TEXT);
CREATE INDEX IF NOT EXISTS phrases_status ON phrases(status);
CREATE INDEX IF NOT EXISTS phrases_niche ON phrases(niche);
CREATE TABLE IF NOT EXISTS names(
  phrase TEXT, name TEXT, sv INTEGER, search INTEGER DEFAULT 0, asins TEXT, done_at TEXT, same INTEGER DEFAULT 1,
  PRIMARY KEY(phrase, name));
"""
STOPWORDS = {"for", "with", "and", "the", "a", "an", "of", "to", "in", "on"}


def now():
    return datetime.datetime.now().isoformat(timespec="seconds")


def norm(text):
    """Lower case, single spaces, no invisible or symbol characters (Cerebro's page copy carries U+FFFC, which
    made 81 phrases look new: '\ufffc' + a phrase passed the duplicate check against the phrase)."""
    text = "".join(c for c in (text or "") if c.isspace() or unicodedata.category(c) not in ("So", "Cf", "Cc", "Co"))
    return re.sub(r"\s+", " ", text.strip().lower())


def fold(text):
    """norm() without accents or combining marks: 'ni\u00f1os' and 'nin\u0308os' are both 'ninos'."""
    return "".join(c for c in unicodedata.normalize("NFKD", norm(text)) if not unicodedata.combining(c))


def vkey(phrase):
    """Same words in any order, singular/plural, hyphens and filler words ignored:
    'wall mount birdhouses' == 'birdhouse for wall-mount'. One Amazon check covers them all."""
    words = []
    for w in re.split(r"[\s\-]+", phrase):
        if not w or w in STOPWORDS:
            continue
        if len(w) > 3 and w.endswith("es") and not w.endswith("ses"):
            w = w[:-2]
        elif len(w) > 3 and w.endswith("s") and not w.endswith("ss"):
            w = w[:-1]
        words.append(w)
    return " ".join(sorted(words))


def to_int(value):
    """'1,438' -> 1438, '>100,000' -> 100000, '-', 'N/A', '' -> None."""
    digits = re.sub(r"[^\d.]", "", str(value or "")).split(".")[0]
    return int(digits) if digits else None


def connect():
    os.makedirs(os.path.dirname(DB), exist_ok=True)
    con = sqlite3.connect(DB, timeout=30)
    con.row_factory = sqlite3.Row
    con.executescript(SCHEMA)
    if "vkey" not in [r[1] for r in con.execute("PRAGMA table_info(phrases)")]:
        con.execute("ALTER TABLE phrases ADD COLUMN vkey TEXT")
        con.executemany("UPDATE phrases SET vkey=? WHERE phrase=?",
                        [(vkey(r[0]), r[0]) for r in con.execute("SELECT phrase FROM phrases").fetchall()])
        con.execute("CREATE INDEX IF NOT EXISTS phrases_vkey ON phrases(vkey)")
        dedupe(con)
        con.commit()
    have = [r[1] for r in con.execute("PRAGMA table_info(phrases)")]
    for col, kind in (("seasonal", "INTEGER"), ("price", "REAL"), ("unit_cost", "REAL"), ("ship_cost", "REAL"),
                      ("fees", "REAL"), ("profit", "REAL"), ("weight_kg", "REAL"), ("img", "TEXT"), ("note", "TEXT"), ("img_url", "TEXT"),
                      ("positions", "TEXT"), ("ship_kg", "REAL"), ("asin_csv", "TEXT"), ("names_at", "TEXT"),
                      ("sv_avg", "INTEGER"), ("sv_months", "TEXT"), ("sv_since", "TEXT"), ("kw_csv", "TEXT"), ("suggest", "TEXT"),
                      ("names_picked", "INTEGER"), ("what", "TEXT"), ("sv_all", "INTEGER"), ("sv_year", "INTEGER")):
        if col not in have:
            con.execute("ALTER TABLE phrases ADD COLUMN %s %s" % (col, kind))
    if "sv_all" not in have:   # 2026-12-10: phrases still waiting for Amazon read their chart again under the new average
        con.execute("UPDATE phrases SET sv_avg=NULL WHERE status='ok'")
    have = [r[1] for r in con.execute("PRAGMA table_info(names)")]
    for col, kind in (("sv_avg", "INTEGER"), ("sv_since", "TEXT")):
        if col not in have:
            con.execute("ALTER TABLE names ADD COLUMN %s %s" % (col, kind))
    con.commit()
    return con


def dedupe(con):
    """One phrase per vkey: keep one already judged/checked, else the highest search volume; file the
    waiting rest as variants."""
    groups = {}
    for phrase, key, status, sv in con.execute("SELECT phrase, vkey, status, sv FROM phrases WHERE status!='filtered'"):
        groups.setdefault(key, []).append((status in ("new", "ok"), -(sv or 0), phrase))
    for items in groups.values():
        items.sort()
        for waiting, _, phrase in items[1:]:
            if waiting:
                con.execute("UPDATE phrases SET status='filtered', reason=? WHERE phrase=?",
                            ("variant of " + items[0][2], phrase))


def backlog(con):
    return con.execute("SELECT count(*) FROM phrases WHERE status IN ('new','ok','check')").fetchone()[0]


def number_verdict(phrase, sv, td, competing=None):
    """None when the numbers pass, else the reason."""
    if len(phrase.split()) < MIN_WORDS:
        return "one word"
    if sv is None or sv <= SV_MIN:
        return "search volume <= %d" % SV_MIN
    if sv > SV_MAX:
        return "search volume > %d" % SV_MAX
    if td is None or td >= TD_MAX:
        return "title density >= %d" % TD_MAX
    if competing is not None and competing >= COMPETING_MAX:
        return "competing products >= %s" % fmt(COMPETING_MAX)
    return None


def score(sv, td, sales, product_hits):
    """0-100: fewer real competitors, lower title density, more searches and sales score higher."""
    comp = 40 * (1 - product_hits / (MAX_COMPETITORS + 1))
    dens = 15 * (1 - min(td, TD_MAX) / TD_MAX)
    demand = 25 * min(1.0, max(0.0, math.log(max(sv or 1, 1) / SV_MIN) / math.log(SV_MAX / SV_MIN)))
    sell = 20 * min(1.0, (sales or 0) / SALES_FULL)
    return round(comp + dens + demand + sell)


def sv_of(row):
    """The search volume the rules use: sv_stats() once Helium's chart was read, else Cerebro's number."""
    return row["sv_avg"] if row["sv_avg"] is not None else row["sv"]


def sv_stats(months, anchor):
    """(average since the first month with searches, this calendar year's average or None, seasonal) from Helium's
    monthly chart [{month, sv}] up to anchor ("YYYY-MM"). This year's average only for a keyword searched for more
    than a year, once the year has YEAR_MONTHS_MIN months; seasonal needs a year of searches (owner, 2026-12-10)."""
    since = sv_start(months, anchor)
    if not since:
        return 0, None, False
    by = {x["month"]: int(x.get("sv") or 0) for x in months}
    first, end = month_no(since.lstrip("<")), month_no(anchor)
    vals = [by.get("%04d-%02d" % (n // 12, n % 12 + 1), 0) for n in range(first, end + 1)]
    year_n = end % 12 + 1
    year = round(sum(vals[-year_n:]) / year_n) if len(vals) > 12 and year_n >= YEAR_MONTHS_MIN else None
    last = sorted(vals[-12:])
    seasonal = len(vals) >= 12 and last[-1] > 0 and sum(last[:10]) / 10 <= SEASON_REST_MAX * sum(last[10:]) / 2
    return round(sum(vals) / len(vals)), year, seasonal


def sv_lines(r):
    """The card's search volume: this year's average (when the rules use it) and the one since people started."""
    if r["sv_all"] is None:   # no chart read under the 2026-12-10 rule
        return ["متوسط السيرش فوليوم: %s" % fmt(r["sv_avg"]) if r["sv_avg"] is not None else "السيرش فوليوم: %s" % fmt(r["sv"])]
    return (["متوسط السيرش فوليوم السنة دي: %s" % fmt(r["sv_year"])] if r["sv_year"] is not None else []) + \
        ["متوسط السيرش فوليوم من أول ما بدأ: %s" % fmt(r["sv_all"])]


def month_no(ym):
    y, m = map(int, ym.split("-"))
    return y * 12 + m - 1


def sv_start(months, anchor):
    """The first month the keyword had searches, "YYYY-MM"; "<YYYY-MM" when it had them from the chart's first month
    on (older than the chart); None when it never had any. Shown on the card: how long people have searched for it."""
    hit = sorted(x["month"] for x in months if (x.get("sv") or 0) > 0)
    if not hit:
        return None
    return ("<" if month_no(anchor) - month_no(hit[0]) >= CHART_MONTHS - 1 else "") + hit[0]


def since_text(since, today=None):
    """'من حوالي سنتين (2024-11)': how long ago people started searching, from sv_start(); '' when unknown."""
    if not since:
        return ""
    if since.startswith("<"):
        return "من أكتر من %d سنين" % (CHART_MONTHS // 12)
    t = today or datetime.date.today()
    age = t.year * 12 + t.month - 1 - month_no(since)
    if age < 12:
        ago = {0: "الشهر ده", 1: "شهر", 2: "شهرين", 11: "11 شهر"}.get(age, "%d شهور" % age)
    else:
        ago = "حوالي " + {1: "سنة", 2: "سنتين"}.get(round(age / 12), "%d سنين" % round(age / 12))
    return "من %s (%s)" % (ago, since)


def db_keywords(con, phrase):
    """[(keyword, Cerebro search volume)] from the Cerebro rows already in the database that hold the phrase's words
    (all of them for a one- or two-word phrase, all but one for a longer one), highest first. Other names for a product
    no seller's reverse ASIN can give: one nobody sells yet has no sellers (2026-12-08)."""
    words = vkey(phrase).split()
    if not words:
        return []
    groups = [words] if len(words) <= 2 else list(itertools.combinations(words, len(words) - 1))
    where = " OR ".join("(%s)" % " AND ".join("phrase LIKE ?" for _ in g) for g in groups)
    rows = con.execute("SELECT phrase, sv FROM phrases WHERE (%s) AND phrase != ? AND sv >= ? ORDER BY sv DESC LIMIT ?" % where,
                       ["%" + w + "%" for g in groups for w in g] + [phrase, NAMES_MIN_SV, NAMES_OFFER]).fetchall()
    return [(r[0], r[1]) for r in rows]


def title_has(phrase, title):
    """Every word of the phrase appears in the title (word start, so 'bag' matches 'bags')."""
    title = title.lower()
    return all(re.search(r"\b" + re.escape(w), title) for w in phrase.split())


def add_niche(con, name, source, priority, parent=None):
    """False when the niche (or a variant of it: 'birdhouse post' == 'birdhouse posts') already exists."""
    name, key = norm(name), vkey(norm(name))
    if not name or any(vkey(n) == key for (n,) in con.execute("SELECT name FROM niches")):
        return False
    con.execute("INSERT INTO niches(name,parent,source,priority,added_at) VALUES(?,?,?,?,?)",
                (name, parent, source, priority, now()))
    return True


def mined_priority(competing):
    """Queue order for a niche the judge found: 50 when Cerebro shows no competing products, down to 10 at
    100,000+ (seeds are 100). The owner: the niche of a low-competition phrase holds more of them."""
    c = 100000 if competing is None else competing
    return round(50 - 40 * min(1.0, math.log10(c + 1) / 5))


def cap_checks(con):
    """A niche gets at most CHECK_PER_NICHE Amazon checks, lowest Cerebro competition first; its other
    approved phrases become 'skip' so the niche can be reported and the next one pulled."""
    for (niche,) in con.execute("SELECT DISTINCT niche FROM phrases WHERE status='ok'").fetchall():
        if con.execute("SELECT 1 FROM phrases WHERE niche=? AND status='new'", (niche,)).fetchone():
            continue  # still being judged: the ranking is not complete yet
        checked = con.execute("SELECT count(*) FROM phrases WHERE niche=? AND status IN ('pass','fail','seasonal','check','names')",
                              (niche,)).fetchone()[0]
        extra = con.execute("SELECT phrase, competing FROM phrases WHERE niche=? AND status='ok' "
                            "ORDER BY competing IS NULL, competing, td LIMIT -1 OFFSET ?",
                            (niche, max(0, CHECK_PER_NICHE - checked))).fetchall()
        con.executemany("UPDATE phrases SET status='skip', reason=? WHERE phrase=?",
                        [("not checked: Cerebro competing %s" % fmt(c), p) for p, c in extra])


# ---------------------------------------------------------------- commands

def cmd_seed(con, names):
    for n in names:
        print(("added  " if add_niche(con, n, "seed", 100) else "exists ") + norm(n))


def cmd_next_niche(con):
    """Print the niche to pull now, or nothing (busy, backlog full, or queue empty)."""
    cutoff = (datetime.datetime.now() - datetime.timedelta(hours=STALE_HOURS)).isoformat(timespec="seconds")
    con.execute("UPDATE niches SET status='queued' WHERE status='pulling' AND pulled_at < ?", (cutoff,))
    if con.execute("SELECT 1 FROM niches WHERE status='pulling'").fetchone():
        return
    cap_checks(con)
    if backlog(con) >= BACKLOG_MAX:
        return
    row = con.execute("SELECT name FROM niches WHERE status='queued' "
                      "ORDER BY priority DESC, added_at LIMIT 1").fetchone()
    if row:
        con.execute("UPDATE niches SET status='pulling', pulled_at=? WHERE name=?", (now(), row["name"]))
        print(row["name"])


def find_columns(header):
    """Map Cerebro CSV headers to our fields by name."""
    h = [norm(x) for x in header]

    def col(*names):
        for n in names:
            if n in h:
                return h.index(n)
        for n in names:
            for i, x in enumerate(h):
                if x.startswith(n) and "trend" not in x:
                    return i
        return None

    cols = {"phrase": col("keyword phrase", "keyword"), "sv": col("search volume"),
            "td": col("title density"), "sales": col("keyword sales"), "cpr": col("cpr"),
            "competing": col("competing products"), "iq": col("cerebro iq score")}
    missing = [k for k in ("phrase", "sv", "td") if cols[k] is None]
    if missing:
        sys.exit("ERROR: CSV has no column for %s; header=%s" % (missing, header))
    return cols


def cmd_import(con, niche, path, cerebro_total=None):
    niche = norm(niche)
    add_niche(con, niche, "manual", 50)
    with open(path, newline="", encoding="utf-8-sig") as f:
        rows = list(csv.reader(f))
    start = next((i for i, r in enumerate(rows) if any(norm(c) in ("keyword phrase", "keyword") for c in r)), None)
    if start is None:
        sys.exit("ERROR: no 'Keyword Phrase' header in %s" % path)
    cols = find_columns(rows[start])
    total = seen = filtered = candidates = 0
    body = sorted(rows[start + 1:], key=lambda r: -(to_int(r[cols["sv"]]) or 0) if cols["sv"] < len(r) else 0)
    for r in body:
        def get(k):
            i = cols[k]
            return r[i] if i is not None and i < len(r) else None
        phrase = norm(get("phrase"))
        if not phrase:
            continue
        total += 1
        sv, td = to_int(get("sv")), to_int(get("td"))
        why = number_verdict(phrase, sv, td, to_int(get("competing")))
        key = vkey(phrase)
        if not why:
            twin = con.execute("SELECT phrase FROM phrases WHERE vkey=? AND status!='filtered' AND phrase!=?",
                               (key, phrase)).fetchone()
            why = "variant of " + twin[0] if twin else None
        cur = con.execute(
            "INSERT OR IGNORE INTO phrases(phrase,niche,status,reason,sv,td,sales,cpr,competing,iq,added_at,vkey)"
            " VALUES(?,?,?,?,?,?,?,?,?,?,?,?)",
            (phrase, niche, "filtered" if why else "new", why, sv, td, to_int(get("sales")),
             to_int(get("cpr")), to_int(get("competing")), to_int(get("iq")), now(), key))
        if cur.rowcount == 0:
            seen += 1
        elif why:
            filtered += 1
        else:
            candidates += 1
    con.execute("UPDATE niches SET status='pulled', pulled_at=?, total_rows=?, candidates=? WHERE name=?",
                (now(), cerebro_total or total, candidates, niche))
    print("niche=%s rows=%d already_seen=%d filtered=%d candidates=%d skipped=%d" % (
        niche, total, seen, filtered, candidates, cap_judge(con, niche)))


def cap_judge(con, niche):
    """Keep the JUDGE_PER_NICHE waiting phrases with the lowest Cerebro competition; the rest become 'skip'."""
    extra = con.execute("SELECT phrase, competing FROM phrases WHERE niche=? AND status='new' "
                        "ORDER BY competing IS NULL, competing, td LIMIT -1 OFFSET ?",
                        (niche, JUDGE_PER_NICHE)).fetchall()
    con.executemany("UPDATE phrases SET status='skip', reason=? WHERE phrase=?",
                    [("not judged: Cerebro competing %s" % fmt(c), p) for p, c in extra])
    return len(extra)


def cmd_requeue(con, niche):
    """A niche claimed but not searched (the day's Cerebro searches are made): back to the queue, no attempt counted."""
    cur = con.execute("UPDATE niches SET status='queued' WHERE name=? AND status='pulling'", (norm(niche),))
    print(("requeued " if cur.rowcount else "not pulling ") + norm(niche))


def cmd_niche_fail(con, niche, reason):
    niche = norm(niche)
    con.execute("UPDATE niches SET attempts=attempts+1, note=?, "
                "status=CASE WHEN attempts+1>=3 THEN 'failed' ELSE 'queued' END WHERE name=?", (reason, niche))
    row = con.execute("SELECT status, attempts FROM niches WHERE name=?", (niche,)).fetchone()
    print("%s -> %s (attempt %s)" % (niche, row["status"], row["attempts"]) if row else "no such niche")


def cmd_drop(con, names):
    """Never search these niches; their waiting phrases are kept as 'skip'."""
    for n in map(norm, names):
        cur = con.execute("UPDATE niches SET status='dropped' WHERE name=? AND status!='reported'", (n,))
        con.execute("UPDATE phrases SET status='skip', reason='niche dropped' WHERE niche=? AND status IN ('new','ok')", (n,))
        print(("dropped " if cur.rowcount else "no such niche (or already reported) ") + n)


def cmd_to_judge(con, limit):
    rows = con.execute("SELECT phrase FROM phrases WHERE status='new' ORDER BY added_at LIMIT ?", (limit,))
    print(json.dumps([r["phrase"] for r in rows], ensure_ascii=False))


def unwrap_claude(data):
    """Accept a raw `claude -p --output-format json` envelope or the structured result itself."""
    if isinstance(data, dict) and data.get("type") == "result":
        if data.get("is_error") or not data.get("structured_output"):
            sys.exit("ERROR: claude: %s" % (data.get("result") or data.get("subtype")))
        data = data["structured_output"]
    return data


def cmd_judge(con, src):
    data = unwrap_claude(json.load(sys.stdin if src == "-" else open(src)))
    items = data["items"] if isinstance(data, dict) else data
    ok = bad = mined = 0
    for it in items:
        good, phrase, seasonal = bool(it.get("ok")), norm(it["phrase"]), bool(it.get("seasonal"))
        cur = con.execute("UPDATE phrases SET status=?, reason=?, judged_at=?, seasonal=? WHERE phrase=? AND status='new'",
                          ("ok" if good else "rejected", (it.get("reason") or "")[:200], now(), int(seasonal), phrase))
        if not cur.rowcount:
            # the model "fixed" a broken letter from Cerebro ("nin\u0308os" came back "ni\u00f1os"): match without accents,
            # or the phrase stays new and goes back to the model every run
            same = [r[0] for r in con.execute("SELECT phrase FROM phrases WHERE status='new'") if fold(r[0]) == fold(phrase)]
            if len(same) != 1:
                continue
            phrase = same[0]
            con.execute("UPDATE phrases SET status=?, reason=?, judged_at=?, seasonal=? WHERE phrase=?",
                        ("ok" if good else "rejected", (it.get("reason") or "")[:200], now(), int(seasonal), phrase))
        ok, bad = ok + good, bad + (not good)
        if not seasonal and 0 < len(norm(it.get("niche")).split()) <= NICHE_MAX_WORDS:
            row = con.execute("SELECT niche, competing FROM phrases WHERE phrase=?", (phrase,)).fetchone()
            mined += add_niche(con, it["niche"], "mined", mined_priority(row["competing"]), parent=row["niche"])
    print("judged ok=%d rejected=%d new_niches=%d" % (ok, bad, mined))


def cmd_to_sv(con, limit):
    """Up to limit keywords still on Cerebro's 30-day number: judge-approved phrases (they wait here before Amazon),
    then the other names of a would-be winner (shown under its card). After the judge, not before: the chart is one
    request per keyword, and Helium answers 429 when asked too fast; ~6% of phrases pass the judge."""
    out = [r[0] for r in con.execute("SELECT phrase FROM phrases WHERE status IN ('ok','check','names') AND sv_avg IS NULL "
                                     "ORDER BY status!='ok', judged_at, phrase LIMIT ?", (limit,))]
    out += [r[0] for r in con.execute("SELECT DISTINCT n.name FROM names n JOIN phrases p ON p.phrase=n.phrase "
                                      "WHERE p.status='names' AND n.same=1 AND n.sv_avg IS NULL ORDER BY n.sv DESC LIMIT ?",
                                      (max(0, limit - len(out)),))]
    print("\n".join(dict.fromkeys(out)))


def cmd_sv_apply(con, path):
    """Save the search volume from sv-history.sh's file {keyword: [{month, sv}]} (sv_stats, owner 2026-12-10). The chart
    ends at the newest month in the file; a keyword Helium has no chart for gets 0. The rules use this year's average when
    there is one, else the average since the first search: outside SV_MIN..SV_MAX the phrase is filtered before Amazon.
    A seasonal chart marks the phrase seasonal (listed apart, like the judge's)."""
    data = json.load(open(path))
    anchor = max((x["month"] for v in data.values() for x in v), default=None)
    dropped = 0
    for kw, months in data.items():
        all_avg, year, seasonal = sv_stats(months, anchor) if anchor and months else (0, None, False)
        avg, since = all_avg if year is None else year, sv_start(months, anchor) if anchor and months else None
        con.execute("UPDATE phrases SET sv_avg=?, sv_all=?, sv_year=?, sv_since=?, seasonal=max(coalesce(seasonal, 0), ?) "
                    "WHERE phrase=?", (avg, all_avg, year, since, int(seasonal), kw))
        con.execute("UPDATE names SET sv_avg=?, sv_since=? WHERE name=?", (avg, since, kw))
        if avg <= SV_MIN or avg > SV_MAX:
            what = ("no chart" if not months else "no searches" if not since else
                    "%s average" % anchor[:4] if year is not None else "average since %s" % since.lstrip("<"))
            dropped += con.execute("UPDATE phrases SET status='filtered', reason=? WHERE phrase=? AND status IN ('ok','check','names')",
                                   ("search volume %s (%s) %s" % (
                                       fmt(avg), what, "<= %s" % fmt(SV_MIN) if avg <= SV_MIN else "> %s" % fmt(SV_MAX)),
                                    kw)).rowcount
    for (p,) in con.execute("SELECT DISTINCT n.phrase FROM names n JOIN phrases p ON p.phrase=n.phrase WHERE p.status='names' "
                            "AND n.name IN (%s)" % ",".join("?" * len(data)), list(data)).fetchall() if data else []:
        names_done(con, p)
    con.commit()
    print("SV keywords=%d filtered=%d" % (len(data), dropped))


def cmd_to_check(con, limit):
    """Oldest niche first (so its report goes out), lowest Cerebro competition first inside it."""
    cap_checks(con)
    rows = con.execute("SELECT p.phrase FROM phrases p LEFT JOIN niches n ON n.name=p.niche "
                       "WHERE p.status='ok' AND p.sv_avg IS NOT NULL ORDER BY n.pulled_at, p.competing IS NULL, p.competing, p.td "
                       "LIMIT ?", (limit,))
    for r in rows:
        print(r["phrase"])


def load_serp(path):
    with open(path) as f:
        data = json.load(f)
    return data.get("results", data) if isinstance(data, dict) else data


def cmd_titles(path):
    """Compact numbered list for the model: pos, [AD] for sponsored, reviews, price, title."""
    for r in load_serp(path):
        print("%s%s (%s rev) %s %s" % (r.get("pos"), " [AD]" if r.get("sponsored") else "",
                                       r.get("reviews") if r.get("reviews") is not None else "?",
                                       r.get("price") or "-", (r.get("title") or "")[:90]))


def num(x):
    try:
        return None if x is None or x == "" else float(x)
    except (TypeError, ValueError):
        return None


def verdict(hits, a):
    """(status, reason) from the real competitor count and the vision model's read of the product (a dict:
    price, unit_cost, shipping, amazon_fees, weight_kg, ship_kg, expires, seasonal). The owner's rules, 2026-12-03..05."""
    if a.get("expires"):
        return "fail", "has an expiry date"
    w, sw = num(a.get("weight_kg")), num(a.get("ship_kg"))
    unit, ship, price = num(a.get("unit_cost")), num(a.get("shipping")), num(a.get("price"))
    if price is not None and price > PRICE_MAX:
        return "fail", "price $%.2f over $%d" % (price, PRICE_MAX)
    if ship is not None and price and ship > SHIP_SHARE_MAX * price:   # costly to ship = cheaper to make in the US
        return "fail", "shipping $%.2f is over %d%% of the price $%.2f (ships as %.1f kg)" % (
            ship, round(SHIP_SHARE_MAX * 100), price, sw if sw is not None else (w or 0))
    if unit is not None and ship is not None and ship > unit:
        return "fail", "shipping $%.2f costs more than the product $%.2f" % (ship, unit)
    if hits > MAX_COMPETITORS:   # the owner (2026-12-06): more than 6 sellers is out, seasonal or not
        return "fail", "%d competitors" % hits
    sv = num(a.get("sv"))
    if hits > FEW_COMPETITORS and (sv or 0) < SV_FOR_MORE:   # 3 to 6 sellers only with 10,000+ searches
        return "fail", "%d competitors, search volume %s under %s" % (hits, fmt(sv and int(sv)), fmt(SV_FOR_MORE))
    if a.get("seasonal"):
        return "seasonal", "seasonal"
    price, parts = num(a.get("price")), [num(a.get(k)) for k in ("unit_cost", "shipping", "amazon_fees")]
    cost = None if None in parts else sum(parts)
    if price is not None and price < PRICE_MIN:
        if hits == 0 and cost is not None and cost <= CHEAP_COST_MAX:
            return "pass", "under $%d, no competitor, costs $%.2f" % (PRICE_MIN, cost)
        if hits == 1 and cost is not None and price - cost > CHEAP_PROFIT_MIN:
            return "pass", "under $%d, one competitor, profit $%.2f" % (PRICE_MIN, price - cost)
        return "fail", "price $%.2f under $%d" % (price, PRICE_MIN)
    if price is not None and cost is not None and price <= cost:
        return "fail", "no profit: price $%.2f, costs $%.2f" % (price, cost)
    return "pass", ""


def cmd_serp(con, phrase, path, product_arg, a=None, hold=False):
    """Save one Amazon check. product_arg = organic positions that ARE the product; a = the model's read.
    hold: a phrase that would pass or be seasonal waits as 'check' for a second read; on a 'check' row the
    competitors are every position either read picked (owner, 2026-12-06: no seller may be missed)."""
    a = a or {}
    phrase = norm(phrase)
    row = con.execute("SELECT * FROM phrases WHERE phrase=?", (phrase,)).fetchone()
    if not row:
        sys.exit("ERROR: unknown phrase: %s" % phrase)
    results = load_serp(path)
    organic = [r for r in results if not r.get("sponsored")]
    picked = {int(x) for x in re.findall(r"\d+", product_arg or "")}
    second = row["status"] == "check"
    if second:
        picked |= {int(x) for x in re.findall(r"\d+", row["positions"] or "")}
    title_hits = sum(1 for r in organic if title_has(phrase, r.get("title") or ""))
    product_hits = sum(1 for r in organic if int(r.get("pos", -1)) in picked)
    # more than MAX_COMPETITORS titles with every word of the phrase: that many compete for it, whatever the vision
    # count (2026-12-05: Astra counted 3 on a page of 45 listings of the product; the phrase added "dishwasher safe").
    # Below that the vision count stands: such titles are also accessories and keyword stuffing.
    if title_hits > MAX_COMPETITORS:
        product_hits = max(product_hits, title_hits)
    seasonal = bool(a.get("seasonal") or row["seasonal"])
    s = score(sv_of(row), row["td"], row["sales"], product_hits)
    parts = [num(a.get(k)) for k in ("unit_cost", "shipping", "amazon_fees")]
    size = [num(x) for x in (a.get("size_cm") or [])][:3]
    w = num(a.get("weight_kg"))
    ship_kg = None
    if len(size) == 3 and None not in size and w is not None:   # shipping weight and cost are arithmetic, done here
        ship_kg = round(max(w, size[0] * size[1] * size[2] / DIM_DIVISOR), 2)
        parts[1] = round(ship_kg * SHIP_USD_PER_KG, 2)
    price = num(a.get("price"))   # the model's estimate; the real average of the competitors' prices wins
    real = [p for p in (num(re.sub(r"[^\d.]", "", str(r.get("price") or ""))) for r in organic
                        if int(r.get("pos", -1)) in picked) if p]
    if real:
        price = round(sum(real) / len(real), 2)
    fba = num(a.get("fba_fee"))   # the model gives the FBA fee only; the 15% referral fee is arithmetic, done here
    if fba is not None and price is not None:
        parts[2] = round(fba + 0.15 * price, 2)
    status, why = verdict(product_hits, dict(a, seasonal=seasonal, price=price, amazon_fees=parts[2], shipping=parts[1],
                                             ship_kg=ship_kg, sv=sv_of(row)))
    if hold and not second and status in ("pass", "seasonal"):
        status, why = "check", "waiting for a second read"
    elif second and status in ("pass", "seasonal"):   # owner 2026-12-06: the sellers of its other names count too
        status, why = "names", "waiting for other names"
    profit = None if price is None or None in parts else round(price - sum(parts), 2)
    pos = int(num(a.get("image_pos")) or 0)
    img = next((r.get("img") for r in results if int(r.get("pos", -1)) == pos), None) or ""
    con.execute("UPDATE phrases SET status=?, reason=?, organic=?, title_hits=?, product_hits=?, score=?, serp_file=?,"
                " checked_at=?, seasonal=?, price=?, unit_cost=?, ship_cost=?, fees=?, profit=?, weight_kg=?, note=?,"
                " img=NULL, img_url=?, positions=?, ship_kg=? WHERE phrase=?",
                (status, why or row["reason"], len(organic), title_hits, product_hits, s, path, now(), int(seasonal),
                 price, parts[0], parts[1], parts[2], profit, num(a.get("weight_kg")), (a.get("note") or "")[:300],
                 img, ",".join(str(x) for x in sorted(picked)), ship_kg, phrase))
    print("%s %s competitors=%d title_hits=%d organic=%d score=%d%s" % (
        status.upper(), phrase, product_hits, title_hits, len(organic), s, " (%s)" % why if why else ""))
    if status == "names" and merge_twin(con, phrase):
        return
    if status == "pass":   # the shell fetches this photo (or searches outside Amazon when there is none)
        print("IMG\t%s\t%s" % (phrase, img))


def cmd_prefilter(con, phrase, path):
    """Before the vision model: a phrase whose words fill TITLE_FAIL_MIN+ organic titles fails here, saving its
    model calls."""
    phrase = norm(phrase)
    organic = [r for r in load_serp(path) if not r.get("sponsored")]
    hits = sum(1 for r in organic if title_has(phrase, r.get("title") or ""))
    if hits < TITLE_FAIL_MIN:
        return
    for (p,) in con.execute("SELECT n.phrase FROM names n JOIN phrases p ON p.phrase=n.phrase WHERE n.name=? "
                            "AND n.search=1 AND n.asins IS NULL AND p.status='names'", (phrase,)).fetchall():
        cmd_name_read(con, p, phrase, path, "")
    row = con.execute("SELECT * FROM phrases WHERE phrase=? AND status='ok'", (phrase,)).fetchone()
    if not row:
        return
    con.execute("UPDATE phrases SET status='fail', reason=?, organic=?, title_hits=?, product_hits=?, score=?,"
                " serp_file=?, checked_at=? WHERE phrase=?",
                ("%d page-1 titles match (no vision needed)" % hits, len(organic), hits, hits,
                 score(sv_of(row), row["td"], row["sales"], hits), path, now(), phrase))
    print("FAIL %s title_hits=%d (no vision)" % (phrase, hits))


def cmd_serp_apply(con, batch_path, hold=False):
    """Save the model's read: stdin = {"items":[{"phrase","positions",...}]}, batch = phrase<TAB>serp file."""
    files = dict(l.rstrip("\n").split("\t", 1) for l in open(batch_path) if "\t" in l)
    raw = sys.stdin.read()
    if not raw.strip():
        sys.exit("ERROR: no answer from claude")
    done = set()
    for it in unwrap_claude(json.loads(raw))["items"]:
        phrase = norm(it.get("phrase"))
        if phrase in files and phrase not in done:
            cmd_serp(con, phrase, files[phrase], ",".join(str(x) for x in it.get("positions") or []) or "none", it, hold)
            done.add(phrase)
    missing = [p for p in files if p not in done]
    if missing:
        print("MISSING: " + "; ".join(missing))


def cmd_set_image(con, phrase, path):
    """path '' = looked everywhere, no photo (the card goes out without one)."""
    con.execute("UPDATE phrases SET img=? WHERE phrase=?", (path, norm(phrase)))


def cmd_need_image(con):
    """Passing phrases still without a photo: phrase<TAB>Amazon photo url ('' when no Amazon result is the product)."""
    for r in con.execute("SELECT p.phrase, p.img_url FROM phrases p JOIN niches n ON n.name=p.niche "
                         "WHERE n.status='pulled' AND p.status='pass' AND p.img IS NULL ORDER BY p.checked_at"):
        print("%s\t%s" % (r["phrase"], r["img_url"] or ""))


def cmd_review_fail(con, phrase, reason):
    """The final review (before the niche is sent) took a passing phrase out."""
    cur = con.execute("UPDATE phrases SET status='fail', reason=? WHERE phrase=? AND status='pass'",
                      (("review: " + reason)[:200], norm(phrase)))
    print(("review-failed " if cur.rowcount else "not a passing phrase: ") + norm(phrase))


# ---------------------------------------------------------------- other names of a would-be winner

def organic(path):
    return [r for r in load_serp(path) if not r.get("sponsored")]


def akey(r):
    """One listing across pages: its ASIN (pages saved without one fall back to the title)."""
    return r.get("asin") or norm(r.get("title"))[:80]


def picked_of(row):
    return {int(x) for x in re.findall(r"\d+", row["positions"] or "")}


def cmd_to_asin(con):
    """Would-be winners waiting for Cerebro's reverse-ASIN list: phrase<TAB>ASIN,... (its competitors in page order,
    or the first 5 organic results when it has none). With no ASIN at all the model gets the titles only."""
    for r in con.execute("SELECT * FROM phrases WHERE status='names' AND asin_csv IS NULL ORDER BY checked_at").fetchall():
        try:
            org = [x for x in organic(r["serp_file"]) if x.get("asin")]
        except (OSError, ValueError, TypeError):
            org = []
        asins = [x["asin"] for x in org if int(x.get("pos", -1)) in picked_of(r)] or [x["asin"] for x in org[:5]]
        if asins:
            print("%s\t%s" % (r["phrase"], ",".join(asins[:10])))
        else:
            con.execute("UPDATE phrases SET asin_csv='' WHERE phrase=?", (r["phrase"],))


def cmd_asin_import(con, phrase, path):
    """The reverse-ASIN CSV of a would-be winner ('' = Cerebro failed: the model gets the competitors' titles only)."""
    con.execute("UPDATE phrases SET asin_csv=? WHERE phrase=? AND status='names'", (path or "", norm(phrase)))


def read_keywords(path):
    """[(keyword, search volume)] from a Cerebro CSV, highest search volume first; [] when there is none."""
    try:
        with open(path, newline="", encoding="utf-8-sig") as f:
            rows = list(csv.reader(f))
    except (OSError, TypeError):
        return []
    h = [norm(x) for x in rows[0]] if rows else []
    if "keyword phrase" not in h or "search volume" not in h:
        return []
    k, s = h.index("keyword phrase"), h.index("search volume")
    out = {norm(r[k]): to_int(r[s]) for r in rows[1:] if len(r) > max(k, s) and norm(r[k])}
    return sorted(out.items(), key=lambda x: -(x[1] or 0))


def suggest_queries(phrase):
    """Amazon search-suggestion prefixes for a phrase of three words or more: its shorter endings, fewest words first
    ('cute cat shaped tape dispenser' -> 'tape dispenser', 'shaped tape dispenser', 'cat shaped tape dispenser').
    A two-word phrase gets none: its suggestions only add words (owner, 2026-12-08); our own Cerebro rows cover it."""
    w = phrase.split()
    return [" ".join(w[-k:]) for k in range(2, len(w))][:3]


def cmd_to_suggest(con):
    """Would-be winners of three words or more waiting for Amazon's search suggestions: phrase<TAB>prefix|prefix..."""
    for (p,) in con.execute("SELECT phrase FROM phrases WHERE status='names' AND suggest IS NULL ORDER BY checked_at").fetchall():
        if suggest_queries(p):
            print("%s\t%s" % (p, "|".join(suggest_queries(p))))


def cmd_suggest_apply(con, phrase, src):
    """Save Amazon's suggestions for a phrase: a JSON list of strings ([] = none or the lookup failed)."""
    data = json.load(sys.stdin if src == "-" else open(src))
    found = sorted({norm(s) for s in data if isinstance(s, str) and norm(s)}) if isinstance(data, list) else []
    con.execute("UPDATE phrases SET suggest=? WHERE phrase=? AND status='names'", (json.dumps(found), norm(phrase)))


def name_candidates(con, r):
    """{keyword: search volume or None} offered to the names model: the competitors' reverse ASIN, our own Cerebro rows
    with its words (every niche's whole table), and Amazon's suggestions (3+ words, no number). kw_csv: Cerebro on the
    phrase itself, made until 2026-12-15 only."""
    kw = dict(db_keywords(con, r["phrase"]))
    kw.update(read_keywords(r["kw_csv"]))
    kw.update(read_keywords(r["asin_csv"]))
    for s in json.loads(r["suggest"] or "[]"):
        kw.setdefault(s, None)
    kw.pop(r["phrase"], None)
    return {k: v for k, v in kw.items() if v is None or v >= NAMES_MIN_SV}


def cmd_to_names(con, limit):
    """Would-be winners with every candidate source in (reverse ASIN; Amazon's suggestions for three words or more; a
    two-word phrase has our own Cerebro rows, no search of its own since 2026-12-15):
    JSON [{phrase, product, titles, keywords: [[keyword, sv or null]]}]."""
    out = []
    for r in con.execute("SELECT * FROM phrases WHERE status='names' AND asin_csv IS NOT NULL AND names_at IS NULL "
                         "ORDER BY checked_at").fetchall():
        if len(out) >= limit or (len(r["phrase"].split()) > 2 and r["suggest"] is None):
            continue
        try:
            titles = [(x.get("title") or "")[:200] for x in organic(r["serp_file"]) if int(x.get("pos", -1)) in picked_of(r)]
        except (OSError, ValueError, TypeError):
            titles = []
        kws = [[k, v] for k, v in sorted(name_candidates(con, r).items(), key=lambda x: -(x[1] or 0))]
        out.append({"phrase": r["phrase"], "product": r["note"] or "", "titles": titles[:10], "keywords": kws[:NAMES_OFFER]})
    print(json.dumps(out, ensure_ascii=False))


def cmd_names_apply(con, src):
    """Save the model's keywords: {"items": [{"phrase", "same": [...]}]}, the keywords that describe this very product
    (owner 2026-12-07: never broader ones; an old "related" list is ignored). The NAMES_SEARCH with the highest search
    volume go to Amazon, even one that only adds words to the phrase: its page 1 can hold sellers the phrase's page 1
    had no room for."""
    data = json.load(sys.stdin if src == "-" else open(src))
    for it in (data.get("items") or []) if isinstance(data, dict) else data:
        phrase = norm(it.get("phrase"))
        row = con.execute("SELECT * FROM phrases WHERE phrase=? AND status='names' AND names_at IS NULL", (phrase,)).fetchone()
        if not row:
            continue
        sv = name_candidates(con, row)
        names, keys = [], {vkey(phrase)}
        for n in it.get("same") or it.get("names") or []:
            n = norm(n) if isinstance(n, str) else ""
            if n and len(n.split()) <= 8 and vkey(n) not in keys:
                keys.add(vkey(n))
                names.append(n)
        names = sorted(names, key=lambda n: -(sv.get(n) or 0))[:100]
        con.executemany("INSERT OR IGNORE INTO names(phrase,name,sv,search,same) VALUES(?,?,?,0,1)",
                        [(phrase, n, sv.get(n)) for n in names])
        con.execute("UPDATE phrases SET names_at=?, what=? WHERE phrase=?", (now(), (it.get("what") or "")[:400] or None, phrase))
        print("NAMES %s same=%d" % (phrase, len(names)))
        names_done(con, phrase)


def cmd_to_names_search(con):
    """Other names waiting for their Amazon page and its read: phrase<TAB>name<TAB>what the product is (the names
    model's definition, so the page read does not count a look-alike, 2026-12-08)."""
    for r in con.execute("SELECT n.phrase, n.name, p.what FROM names n JOIN phrases p ON p.phrase=n.phrase "
                         "WHERE p.status='names' AND n.search=1 AND n.asins IS NULL ORDER BY p.checked_at"):
        print("%s\t%s\t%s" % (r["phrase"], r["name"], (r["what"] or "").replace("\t", " ").replace("\n", " ")))


def cmd_name_read(con, phrase, name, path, positions):
    """Save an other name's page: the listings the vision model picked there (POSITIONS) and, when more than
    MAX_COMPETITORS organic titles carry every word of the name, those too (the same floor as the phrase's own)."""
    phrase, name = norm(phrase), norm(name)
    picked = {int(x) for x in re.findall(r"\d+", positions or "")}
    org = organic(path)
    titled = [r for r in org if title_has(name, r.get("title") or "")]
    keys = {akey(r) for r in org if int(r.get("pos", -1)) in picked}
    if len(titled) > MAX_COMPETITORS:
        keys |= {akey(r) for r in titled}
    cur = con.execute("UPDATE names SET asins=?, done_at=? WHERE phrase=? AND name=? AND asins IS NULL",
                      (json.dumps(sorted(keys)), now(), phrase, name))
    if cur.rowcount:
        # a phrase with no Amazon photo of its own (nobody sold it under the phrase) takes the first seller's from here:
        # its web photo showed another thing and the review dropped the card (2026-12-08)
        first = next((r for r in org if int(r.get("pos", -1)) in picked and r.get("img")), None)
        if first:
            con.execute("UPDATE phrases SET img_url=?, img=NULL WHERE phrase=? AND coalesce(img_url, '')=''", (first["img"], phrase))
        print("NAME %s <- %s competitors=%d title_hits=%d" % (phrase, name, len(keys), len(titled)))
        names_done(con, phrase)


def names_pick(con, phrase):
    """True once the names to search on Amazon are chosen: when every name has its Helium chart, the NAMES_SEARCH
    with the highest average among those people search at all (any search counts, owner 2026-12-08)."""
    if con.execute("SELECT names_picked FROM phrases WHERE phrase=?", (phrase,)).fetchone()[0]:
        return True
    if con.execute("SELECT 1 FROM names WHERE phrase=? AND same=1 AND sv_avg IS NULL", (phrase,)).fetchone():
        return False
    chosen = [r[0] for r in con.execute("SELECT name FROM names WHERE phrase=? AND same=1 AND sv_since IS NOT NULL "
                                        "ORDER BY sv_avg DESC, name LIMIT ?", (phrase, NAMES_SEARCH))]
    con.executemany("UPDATE names SET search=1 WHERE phrase=? AND name=?", [(phrase, n) for n in chosen])
    con.execute("UPDATE phrases SET names_picked=1 WHERE phrase=?", (phrase,))
    print("PICK %s search=%s" % (phrase, "; ".join(chosen) or "-"))
    return True


def names_done(con, phrase, force=False):
    """Once every name to search has its page read (force: what was read so far), the seller count is the union of
    the phrase's competitors and the names' ones, and the owner's rules decide again."""
    row = con.execute("SELECT * FROM phrases WHERE phrase=? AND status='names'", (phrase,)).fetchone()
    if not row or (row["names_at"] is None and not force) or not (names_pick(con, phrase) or force):
        return
    todo = con.execute("SELECT asins FROM names WHERE phrase=? AND search=1", (phrase,)).fetchall()
    if not force and any(r["asins"] is None for r in todo):
        return
    try:
        union = {akey(r) for r in organic(row["serp_file"]) if int(r.get("pos", -1)) in picked_of(row)}
    except (OSError, ValueError, TypeError):
        union = set()
    read = [json.loads(r["asins"]) for r in todo if r["asins"] is not None]
    for keys in read:
        union |= set(keys)
    hits = max(row["product_hits"] or 0, len(union))
    status, why = verdict(hits, {"seasonal": row["seasonal"], "price": row["price"], "unit_cost": row["unit_cost"],
                                 "shipping": row["ship_cost"], "amazon_fees": row["fees"], "weight_kg": row["weight_kg"],
                                 "ship_kg": row["ship_kg"], "sv": sv_of(row)})
    note = "sellers counted on %d other names" % len(read) if read else "no other name searched"
    if len(todo) > len(read):
        note += "; %d not read in time" % (len(todo) - len(read))
    con.execute("UPDATE phrases SET status=?, reason=?, product_hits=?, score=? WHERE phrase=?",
                (status, "; ".join(x for x in (why, note) if x), hits, score(sv_of(row), row["td"], row["sales"], hits), phrase))
    print("%s %s competitors=%d (phrase %d, %d other names)" % (status.upper(), phrase, hits, row["product_hits"] or 0, len(read)))
    if status in ("pass", "seasonal"):
        merge_twin(con, phrase)


def merge_twin(con, phrase):
    """Two phrases of one niche whose cards show the same product photo are one product (2026-12-17: the group got
    three products as two cards each, and both phrases paid for their own other names): the later one becomes an
    other name of the first, its sellers counted there, with no card and no other names of its own."""
    r = con.execute("SELECT * FROM phrases WHERE phrase=?", (phrase,)).fetchone()
    if not r or not r["img_url"]:
        return False
    k = con.execute("SELECT phrase FROM phrases WHERE niche=? AND img_url=? AND phrase!=? AND status IN ('names','pass','seasonal') "
                    "ORDER BY checked_at, phrase LIMIT 1", (r["niche"], r["img_url"], phrase)).fetchone()
    if not k:
        return False
    try:
        keys = sorted({akey(x) for x in organic(r["serp_file"]) if int(x.get("pos", -1)) in picked_of(r)})
    except (OSError, ValueError, TypeError):
        keys = []
    con.execute("INSERT OR REPLACE INTO names(phrase, name, sv, search, asins, done_at, same, sv_avg, sv_since) "
                "VALUES (?, ?, ?, 1, ?, ?, 1, ?, ?)", (k[0], phrase, r["sv"], json.dumps(keys), now(), r["sv_avg"], r["sv_since"]))
    con.execute("UPDATE phrases SET status='fail', reason=? WHERE phrase=?", ("same product as " + k[0], phrase))
    print("TWIN %s = %s" % (phrase, k[0]))
    return True


def names_stale(con):
    """Decide a phrase stuck on its names, counting from the end of the hunter's last pause: a ChatGPT limit stops
    the page reads for up to a week, and deciding then would leave the other names' sellers uncounted."""
    try:
        resume = datetime.datetime.fromtimestamp(int(open(os.path.expanduser("~/amzhunter/state/hunter-wait")).read()))
    except (OSError, ValueError):
        resume = datetime.datetime.min
    since = datetime.datetime.now() - datetime.timedelta(hours=NAMES_STALE_HOURS)
    if resume > since:
        return
    cut = since.isoformat(timespec="seconds")
    for (p,) in con.execute("SELECT phrase FROM phrases WHERE status='names' AND checked_at < ?", (cut,)).fetchall():
        names_done(con, p, force=True)


def names_shown(con, phrase):
    """The other names listed for a winner: same product, and not one Helium's chart shows no search at all for (a name
    the model knew but shoppers never type), search volume highest first."""
    return con.execute("SELECT name, coalesce(sv_avg, sv) sv, search FROM names WHERE phrase=? AND same=1 "
                       "AND NOT (sv_avg IS NOT NULL AND sv_since IS NULL) ORDER BY coalesce(sv_avg, sv) IS NULL, coalesce(sv_avg, sv) DESC, "
                       "name LIMIT ?", (phrase, NAMES_SHOW)).fetchall()


def names_text(con, phrase):
    """The keywords message under a winner's card: the keywords that describe this very product, search volume highest
    first (🔍 = its sellers were counted). Never broader keywords (owner, 2026-12-07)."""
    rows = names_shown(con, phrase)
    if not rows:
        return ""
    out = ["🔑 كلمات بتوصف المنتج نفسه:"] + ["%s%s — %s" % ("🔍 " if r["search"] else "", esc(r["name"]), fmt(r["sv"]))
                                             for r in rows]
    if any(r["search"] for r in rows):
        out.append("🔍 = بائعينها اتعدّوا ضمن عدد البائعين")
    return "\n".join(out)


def fmt(n):
    return "-" if n is None else "{:,}".format(n)


def money(x):
    return "-" if x is None else "$%.2f" % x


def esc(s):
    return str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def niche_report(con, niche):
    """{"niche", "text", "cards": [{"img", "caption"}]} in Telegram HTML. The owner wants only the winners
    (2026-12-03): one photo per keyword with the keyword, its sellers and the average price; a star and an
    expected price when nobody sells it yet. text = the seasonal list (sellers only), '' when there is none.
    Arabic and English never share a line (the right-to-left layout reorders a mixed line)."""
    rows = con.execute("SELECT * FROM phrases WHERE niche=?", (niche["name"],)).fetchall()
    winners = sorted((r for r in rows if r["status"] == "pass"), key=lambda r: (r["product_hits"], -r["score"]))
    seasonal = sorted((r for r in rows if r["status"] == "seasonal"), key=lambda r: r["product_hits"])
    text = "\n".join(["🎄 منتجات موسمية (عدد البائعين بس):"] +
                     ["%s — %s" % (esc(r["phrase"]), fmt(r["product_hits"])) for r in seasonal]) if seasonal else ""
    cards = []
    for r in winners:
        star = not r["product_hits"]
        price = "-" if r["price"] is None else "%.2f دولار" % r["price"]
        cards.append({"img": r["img"] or "", "caption": "\n".join([
            "%s<b>%s</b>" % ("⭐ " if star else "", esc(r["phrase"])),
            "عدد البائعين: %d" % (r["product_hits"] or 0),
            *sv_lines(r),
            ("سعر متوقع (منتجات مشابهة): %s" if star else "متوسط السعر: %s") % price]
            + (["بدأ البحث عنه: " + since_text(r["sv_since"])] if r["sv_since"] else [])
            + ["كلمات تانية لنفس المنتج: %s" % (("%d (تحت الكارت)" % n) if (n := len(names_shown(con, r["phrase"]))) else "مفيش")]),
            "names": names_text(con, r["phrase"]), "web": bool(r["img"] and not r["img_url"])})   # web = not an Amazon photo
    return {"niche": niche["name"], "text": text, "cards": cards}


def cmd_report(con, name=None, as_json=False):
    """Every pulled niche with nothing left to judge or check: print its report and mark it reported.
    With a name: print that niche's report again without changing anything. --json: a JSON list for tg.py."""
    if name:
        n = con.execute("SELECT * FROM niches WHERE name=?", (norm(name),)).fetchone()
        reps = [niche_report(con, n)] if n else []
    else:
        cap_checks(con)
        names_stale(con)
        reps = []
        for n in con.execute("SELECT * FROM niches n WHERE status='pulled' AND NOT EXISTS(SELECT 1 FROM phrases p "
                             "WHERE p.niche=n.name AND (p.status IN ('new','ok','check','names') OR (p.status='pass' AND p.img IS NULL))) "
                             "ORDER BY pulled_at").fetchall():
            reps.append(niche_report(con, n))
            con.execute("UPDATE niches SET status='reported', reported_at=? WHERE name=?", (now(), n["name"]))
    if as_json:
        if reps:
            print(json.dumps(reps, ensure_ascii=False))
    elif reps:
        print("\n\n".join(r["text"] + "".join("\n\n" + c["caption"] + ("\nMEDIA:" + c["img"] if c["img"] else "")
                                             + ("\n" + c["names"] if c.get("names") else "")
                                             for c in r["cards"]) for r in reps))
    elif name:
        print("no such niche")


def cmd_stats(con):
    print("niches:", dict(con.execute("SELECT status, count(*) FROM niches GROUP BY status").fetchall()))
    print("phrases:", dict(con.execute("SELECT status, count(*) FROM phrases GROUP BY status").fetchall()))
    print("backlog:", backlog(con), "/", BACKLOG_MAX)


def cmd_seen(con, text):
    text = norm(text)
    p = con.execute("SELECT status, reason, niche, sv_avg, sv_all, sv_year, sv_since, seasonal FROM phrases WHERE phrase=?", (text,)).fetchone()
    n = con.execute("SELECT status FROM niches WHERE name=?", (text,)).fetchone()
    print("phrase: %s" % (dict(p) if p else "no"))
    print("niche: %s" % (n["status"] if n else "no"))


USAGE = """commands:
  seed NICHE...                 add seed niches (top priority)
  next-niche                    claim the next niche to pull (prints nothing when busy / backlog full / empty)
  import NICHE CSV [TOTAL]      load the rows read from Cerebro and apply the number rules (TOTAL = Cerebro's keyword count)
  niche-fail NICHE REASON       put a niche back in the queue (failed after 3 tries)
  requeue NICHE                 a claimed niche back in the queue with no attempt counted (no search was made)
  drop NICHE...                 never search these niches (their waiting phrases become skip)
  to-judge [LIMIT]              JSON list of phrases waiting for the judge
  judge FILE|-                  apply {"items":[{"phrase","ok","reason"}]}
  to-sv [LIMIT]                 keywords still waiting for their search volume average (judge-approved phrases, then other names)
  sv-apply FILE                 save the averages from sv-history.sh's JSON; a phrase whose average fails SV_MIN/SV_MAX is filtered
  to-check [LIMIT]              phrases waiting for the Amazon check (with their average), one per line
  titles SERP_JSON              numbered result titles for judging
  serp PHRASE SERP_JSON POSITIONS   save the Amazon check by hand; POSITIONS = organic result numbers that ARE this product, e.g. 1,4,9 (or none)
  prefilter PHRASE SERP_JSON    fail a phrase with TITLE_FAIL_MIN+ matching titles before the vision model (prints FAIL)
  serp-apply BATCH_TSV [--hold]  save the vision reads (stdin) for the phrases in BATCH_TSV (phrase<TAB>file);
                                --hold: a would-be pass waits as 'check' for a second read
  to-recheck                    phrases waiting for their second read: phrase<TAB>serp file
  report [NICHE] [--json]       print finished niche reports (and mark them reported); --json for tg.py
  set-image PHRASE FILE         the product photo sent with a passing phrase ('' = none found)
  need-image                    passing phrases without a photo yet: phrase<TAB>Amazon photo url
  review-fail PHRASE REASON     the final review takes a passing phrase out
  to-asin                       would-be winners waiting for Cerebro's reverse-ASIN list: phrase<TAB>ASIN,...
  asin-import PHRASE CSV        that list ('' = none: the names model gets the competitors' titles only)
  to-suggest                    would-be winners of 3+ words waiting for Amazon's suggestions: phrase<TAB>prefix|prefix
  suggest-apply PHRASE FILE|-   those suggestions, a JSON list of strings
  to-names [LIMIT]              JSON for the names model: phrase, product, competitor titles, keywords [[keyword, sv]]
  names-apply FILE|-            save {"items":[{"phrase","same":[...]}]}; the top NAMES_SEARCH go to Amazon
  to-names-search               other names waiting for their Amazon page and read: phrase<TAB>name
  name-read PHRASE NAME SERP_JSON POSITIONS   save the vision read of an other name's page (POSITIONS as in serp)
  stats | seen TEXT"""


def main(argv):
    if not argv:
        sys.exit(USAGE)
    cmd, args = argv[0], argv[1:]
    if cmd == "titles":
        return cmd_titles(args[0])
    con = connect()
    with con:
        if cmd == "seed":
            cmd_seed(con, args)
        elif cmd == "next-niche":
            cmd_next_niche(con)
        elif cmd == "import":
            cmd_import(con, args[0], args[1], int(args[2]) if len(args) > 2 else None)
        elif cmd == "drop":
            cmd_drop(con, args)
        elif cmd == "niche-fail":
            cmd_niche_fail(con, args[0], " ".join(args[1:]))
        elif cmd == "requeue":
            cmd_requeue(con, args[0])
        elif cmd == "to-judge":
            cmd_to_judge(con, int(args[0]) if args else 60)
        elif cmd == "judge":
            cmd_judge(con, args[0] if args else "-")
        elif cmd == "to-sv":
            cmd_to_sv(con, int(args[0]) if args else 40)
        elif cmd == "sv-apply":
            cmd_sv_apply(con, args[0])
        elif cmd == "to-check":
            cmd_to_check(con, int(args[0]) if args else 5)
        elif cmd == "serp":
            cmd_serp(con, args[0], args[1], args[2] if len(args) > 2 else "")
        elif cmd == "prefilter":
            cmd_prefilter(con, args[0], args[1])
        elif cmd == "serp-apply":
            cmd_serp_apply(con, args[0], "--hold" in args)
        elif cmd == "to-recheck":
            for r in con.execute("SELECT phrase, serp_file FROM phrases WHERE status='check' ORDER BY checked_at"):
                print("%s\t%s" % (r["phrase"], r["serp_file"]))
        elif cmd == "report":
            rest = [a for a in args if a != "--json"]
            cmd_report(con, rest[0] if rest else None, "--json" in args)
        elif cmd == "set-image":
            cmd_set_image(con, args[0], args[1])
        elif cmd == "need-image":
            cmd_need_image(con)
        elif cmd == "review-fail":
            cmd_review_fail(con, args[0], " ".join(args[1:]))
        elif cmd == "to-asin":
            cmd_to_asin(con)
        elif cmd == "asin-import":
            cmd_asin_import(con, args[0], args[1] if len(args) > 1 else "")
        elif cmd == "to-suggest":
            cmd_to_suggest(con)
        elif cmd == "suggest-apply":
            cmd_suggest_apply(con, args[0], args[1])
        elif cmd == "to-names":
            cmd_to_names(con, int(args[0]) if args else 4)
        elif cmd == "names-apply":
            cmd_names_apply(con, args[0] if args else "-")
        elif cmd == "to-names-search":
            cmd_to_names_search(con)
        elif cmd == "name-read":
            cmd_name_read(con, args[0], args[1], args[2], args[3] if len(args) > 3 else "")
        elif cmd == "stats":
            cmd_stats(con)
        elif cmd == "seen":
            cmd_seen(con, " ".join(args))
        else:
            sys.exit(USAGE)


if __name__ == "__main__":
    main(sys.argv[1:])
