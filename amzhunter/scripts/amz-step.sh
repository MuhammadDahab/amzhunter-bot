#!/bin/bash
# amz-step: the hands of the amzhunter bot (Hermes profile amzhunter on the Mac). The owner (2026-12-05) wants the
# workers side by side, not each waiting for the other, so every role is its own --no-agent cron job (wrapper
# amz-step-<role>.sh sets AMZ_ROLE) and they share only the database:
#   cerebro  pulls niche after niche from Cerebro while the backlog is low                               browser space cerebro-export
#   amazon   search volume averages, then Amazon US for every phrase waiting, 30-60 s apart       browser space amazon-serp
#   images   fetches the winners' photos, sends the finished niche reports              browser space product-image
#   judge    new phrases -> GLM-5.3 (OpenCode Go)
#   hunter   Amazon screenshots -> Sol (ChatGPT), web photos -> DeepSeek Flash, final review -> Sol
# Other names (owner, 2026-12-06): a would-be winner's seller count also takes the sellers of the other keywords its
# product sells under: cerebro reads the competitors' reverse-ASIN keywords, judge (GLM) picks the names of the same
# product, amazon searches the top ones, hunter (Sol) reads those pages; amzdb counts the union by ASIN.
# Every model step is one direct call (tools/amz-ask.sh), no agent: the agent in between garbled the calls
# (2026-12-05). All state is in amzdb, so any stop resumes.
# Models: every step has a chain of "provider model effort" entries in config/models.env (tools/models-setup.py writes it
# from the providers this install has; - = the model's default effort), tried in order, skipping a model whose usage
# window is spent (state/pause-<provider>-<model>), so a plan that runs out never stops the bot.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
A="$HOME/amzhunter"; S="$HOME/.hermes/profiles/amzhunter/scripts"; T="$A/state/task"
[ -f "$A/config/models.env" ] || { echo "ERROR: $A/config/models.env missing: run python3 $A/tools/models-setup.py <providers>"; exit 1; }
. "$A/config/models.env"
CHAINS_judge="$JUDGE"; CHAINS_hunter="$VISION1;$VISION2;$NREAD"   # the role rests when all of these are paused
db() { /usr/bin/python3 "$A/amzdb.py" "$@"; }
slug() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9]\{1,\}/-/g; s/^-//; s/-$//'; }
shots() { /usr/bin/python3 -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("shots") or []))' "$1"; }
mkdir -p "$T" "$A/images" "$A/state/send"

# ── the role's run ──
ROLE="${AMZ_ROLE:?run a wrapper amz-step-<role>.sh}"
quiet() { echo '{"wakeAgent": false}'; exit 0; }
notify() {   # $1 = Arabic line for the group, $2 = detail (state/alerts.log only); the same line at most once an hour.
  # Owner: suppress manual-intervention spam only; keep reports and other alerts unchanged.
  case "$1" in *"محتاج حد يكمّل"*)
    printf '%s %s\n%s\n' "$(date '+%F %T')" "$1" "$(printf '%s' "$2" | tail -c 400)" >> "$A/state/alerts.log"
    return 0 ;;
  esac
  # The script sends it itself: the jobs deliver nothing (2026-12-05: a model's reply reached the group twice).
  local f="$A/state/last-alert" key
  key=$(printf '%s' "$1" | cksum)
  [ "$(cat "$f" 2>/dev/null)" = "$key" ] && [ -n "$(find "$f" -mmin -60 2>/dev/null)" ] && return 0
  echo "$key" > "$f"
  printf '%s %s\n%s\n' "$(date '+%F %T')" "$1" "$(printf '%s' "$2" | tail -c 400)" >> "$A/state/alerts.log"
  printf '⚠️ %s' "$1" | /usr/bin/python3 -c 'import html,json,sys; print(json.dumps([{"niche": "alert", "text": html.escape(sys.stdin.read()), "cards": []}]))' |
    /usr/bin/python3 "$A/tg.py" 2>> "$A/state/tg.err"
}
alert() { notify "$@"; quiet; }
lock() {   # one run of a role at a time; a lock older than 70 min is left from a killed run
  L="$A/state/$ROLE.lock"
  if ! mkdir "$L" 2>/dev/null; then
    [ -n "$(find "$L" -maxdepth 0 -mmin -70 2>/dev/null)" ] && quiet
    rm -rf "$L"; mkdir "$L" || quiet
  fi
  trap 'rm -rf "$L"' EXIT
}
# a page fetched in the last 24 h with its screenshots
fresh_serp() { [ -n "$(find "$1" -mmin -1440 2>/dev/null)" ] && grep -q '"shots"' "$1"; }

# Optional per-install hooks in config/hooks/ (none ship with the bot): net-check.sh fails when the network is too slow
# for the browser, net-reset.sh resets it. AMZ_NO_BROWSER_CHECK is for the local test only.
hook() { [ -x "$A/config/hooks/$1.sh" ] || return 0; "$A/config/hooks/$1.sh"; }
browser_up() {   # the network fast enough, ego lite running on a Mac (not a login item: open it after a restart or a crash);
  # elsewhere tools/chromium.mjs starts Chromium itself
  # A short cut (a few minutes) heals by itself: the role rests and tries again next run. One role resets the network, not
  # two at once, and the group hears once, only when it stays down for 30 minutes (owner, 2026-12-25: 11 alerts in a week, none to act on)
  local d="$A/state/net-down" r="$A/state/net-reset.lock" why
  if ! hook net-check > /dev/null; then
    [ -e "$d" ] || date +%s > "$d"
    [ -n "$(find "$r" -maxdepth 0 -mmin +3 2>/dev/null)" ] && rmdir "$r" 2>/dev/null
    mkdir "$r" 2>/dev/null || quiet
    hook net-reset; why=$(hook net-check 2>&1) || {
      log "$ROLE network down since $(cat "$d"): $(tail -1 <<< "$why" | cut -c1-200)"
      [ $(( $(date +%s) - $(cat "$d") )) -ge 1800 ] && mkdir "$A/state/net-told" 2>/dev/null &&
        notify "النت مقطوع أو بطيء جداً على جهاز البوت بقاله أكتر من نص ساعة. البوت بيجرّب لوحده كل كام دقيقة" "$why"
      rmdir "$r" 2>/dev/null; quiet; }
    rmdir "$r" 2>/dev/null
  fi
  rm -f "$d"; rmdir "$A/state/net-told" 2>/dev/null
  [ -n "${AMZ_NO_BROWSER_CHECK:-}" ] || [ "${AMZ_BROWSER:-}" = chromium ] || ! command -v ego-browser >/dev/null ||
    pgrep -qf "ego lite.app/Contents/MacOS" || { open -g -a "ego lite"; sleep 20; }
}

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$A/state/models.log"; }
pause_file() { printf '%s/state/pause-%s-%s' "$A" "$1" "$(slug "$2")"; }   # holds the epoch the model is back
resume_at() { cat "$(pause_file "$1" "$2")" 2>/dev/null || echo 0; }
paused() {   # every model this role can use is in a usage-window pause; the role then notes when the first is back
  # (state/<role>-wait: amzdb's names timer counts from it)
  local chains entry p m e first=0
  eval "chains=\${CHAINS_$ROLE:-}"
  [ -n "$chains" ] || return 1
  while IFS= read -r entry; do
    read -r p m _ <<< "$entry"; [ -n "$m" ] || continue
    e=$(resume_at "$p" "$m"); [ "$e" -gt "$(date +%s)" ] 2>/dev/null || return 1
    { [ $first -eq 0 ] || [ "$e" -lt $first ]; } && first=$e
  done <<< "$(tr ';' '\n' <<< "$chains")"
  echo $first > "$A/state/$ROLE-wait"
}
once() {   # every item goes to the model at most once a run (a reply with no JSON, or for another phrase, waits)
  grep -Fxq -- "$1" "$T/once-$ROLE" 2>/dev/null && return 1; echo "$1" >> "$T/once-$ROLE"; }
ask() {   # $1 = answer file, $2 = model chain, $3 = prompt file, then images. The chain's models in order, skipping
  # one in a pause. A reply with no JSON: return 1 (the item is tried again next run). A failed call pauses that model
  # with no message until its window resets when the 429 says when (resets_in_seconds), else 15 min, and the next
  # model answers (a timeout or network fault pauses it 2 min). Every model paused: return 3.
  local out="$1" chain="$2" t r entry p m e; shift 2
  while IFS= read -r entry; do
    read -r p m e <<< "$entry"; [ -n "$m" ] || continue
    [ "$(resume_at "$p" "$m")" -gt "$(date +%s)" ] 2>/dev/null && continue
    [ "$e" = "-" ] && e=""
    t=$SECONDS
    AMZ_EFFORT="$e" "$A/tools/amz-ask.sh" "$p" "$m" "$@" > "$out" 2> "$out.err" &&
      { log "$ROLE $(basename "$out") ok $p $m ${e:-default} $((SECONDS - t))s $(grep -o 'in=.*' "$out.err" | head -1)"; return 0; }
    log "$ROLE $(basename "$out") $p $m: $(tail -c 300 "$out.err" | tr '\n' ' ')"
    grep -q "no JSON in the reply" "$out.err" && return 1
    r=$(grep -o "resets_in_seconds'*\"*: *[0-9]*" "$out.err" | grep -o "[0-9]*$" | head -1)
    # a spent window waits for its reset (else 15 min); a passing fault (a timeout, a network drop) only 2 min
    [ -n "$r" ] || grep -qiE "429|usage.limit|rate.limit|quota|resets" "$out.err" || r=60
    if grep -qiE "not logged in|/login|oauth token|authentication_error" "$out.err"; then
      r=3600
      case $p in   # 2026-12-19: a revoked ChatGPT token was reported as a Claude login
        claude-*) notify "حساب Claude ${p#claude-} محتاج تسجيل دخول على جهاز البوت (CLAUDE_CONFIG_DIR=~/.claude-${p#claude-} claude)" "$(tail -c 300 "$out.err")" ;;
        *) notify "حساب $p محتاج تسجيل دخول على جهاز البوت:
hermes -p amzhunter auth add $p --type oauth" "$(tail -c 300 "$out.err")" ;;
      esac
    fi
    echo $(( $(date +%s) + ${r:-840} + 60 )) > "$(pause_file "$p" "$m")"
  done <<< "$(tr ';' '\n' <<< "$chain")"
  return 3
}

review() {   # a niche with everything checked: its winners get Sol's last look, then the images worker sends it.
  # The niche is marked reported at once, so its cards wait in $T/review-*.todo until the review is applied.
  local r f niche
  r=$(db report --json) || alert "قاعدة البيانات مش بترد (report)" "$r"
  [ -n "$r" ] && printf '%s' "$r" | /usr/bin/python3 -c 'import json,os,re,sys
for rep in json.load(sys.stdin):
    name = re.sub("[^a-z0-9]+", "-", rep["niche"].lower())
    if rep["cards"]:
        json.dump(rep, open(os.path.join(sys.argv[1], "review-%s.todo" % name), "w"), ensure_ascii=False)
    elif rep["text"]:   # no winner: only its seasonal list goes out, with no review
        json.dump([rep], open(os.path.join(sys.argv[2], name + ".json"), "w"), ensure_ascii=False)' "$T" "$A/state/send"
  for f in "$T"/review-*.todo; do
    [ -e "$f" ] || return 1
    once "$f" || continue
    niche=$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["niche"])' "$f")
    { cat "$A/prompts/review.md"; echo; /usr/bin/python3 -c 'import json,sys; m = 0
for c in json.load(open(sys.argv[1]))["cards"]:
    m += bool(c["img"]); web = " (a web image search result, not a seller\x27s photo: never drop the card for its photo)"
    print("=== CARD\nPHOTO: " + ("attached image %d" % m + (web if c.get("web") else "") if c["img"] else "(none)")
          + "\n" + c["caption"])' "$f"; } > "${f%.todo}.prompt"   # 2026-12-08: a card was dropped twice for its web photo
    ask "${f%.todo}.json" "$REVIEW" "${f%.todo}.prompt" $(/usr/bin/python3 -c 'import json,sys
print(" ".join(c["img"] for c in json.load(open(sys.argv[1]))["cards"] if c["img"]))' "$f") || continue
    /usr/bin/python3 -c 'import json,sys
for d in json.load(open(sys.argv[1])).get("drop", []): print(d["phrase"] + "\t" + d.get("reason", ""))' "${f%.todo}.json" |
      while IFS=$'\t' read -r p why; do db review-fail "$p" "$why" >> "$A/state/models.log"; done
    db report "$niche" --json > "$A/state/send/$(slug "$niche").json" && rm -f "${f%.todo}".*
    return 0
  done
  return 1
}

names() {   # would-be winners: a strong model picks, from the candidates (reverse ASIN, Amazon's suggestions, our own
  # Cerebro rows: every niche's whole table, so no Cerebro search of its own, owner 2026-12-15) and what it knows, the other names the same product sells under; amzdb keeps
  # the ones Helium shows any search for and sends the top ones to Amazon.
  local p j f n=0
  rm -f "$T"/names-*
  while IFS=$'\t' read -r p j; do
    [ -n "$p" ] || continue
    f="$T/names-$(slug "$p")"; once "$f" || continue
    { cat "$A/prompts/names.md"; printf '\nPHRASE: %s\n%s\n' "$p" "$j"; } > "$f.prompt"
    ask "$f.json" "$NAMES" "$f.prompt" > /dev/null &
    n=$((n + 1))
  done < <(db to-names 20 | /usr/bin/python3 -c 'import json,sys
for x in json.load(sys.stdin): print(x["phrase"] + "\t" + json.dumps(x, ensure_ascii=False))')
  [ $n -gt 0 ] || return 1
  wait; paused && quiet
  cat "$T"/names-*.json 2>/dev/null | /usr/bin/python3 -c 'import json,sys
items = []
for line in sys.stdin:
    try: items += json.loads(line)["items"]
    except Exception: pass
print(json.dumps({"items": items}))' | db names-apply - >> "$A/state/models.log"
  return 0
}

rest_cerebro() {   # a WAIT from a Cerebro tool: rest until its until=<epoch> (the 24-hour cap), else an hour (Helium's uses)
  local t; t=$(sed -n 's/.*until=\([0-9]*\).*/\1/p' <<< "$1" | tail -1)
  echo "${t:-$(( $(date +%s) + 3600 ))}" > "$A/state/pause-cerebro"; log "cerebro rests: $(grep -m1 '^WAIT' <<< "$1")"
  # the plan ended or the login stopped: one line to the group per outage (the flag goes with the next search that works)
  grep -q '^WAIT: Helium needs a person' <<< "$1" && [ ! -e "$A/state/helium-down" ] && { touch "$A/state/helium-down"
    notify "Helium 10 واقف (الاشتراك أو تسجيل الدخول). البحث عن كلمات جديدة مستني لحد ما يرجع، ومفيش كلمة ضاعت" "$1"; }
  return 0
}

svfill() {   # owner 2026-12-10: search volume = an average of Helium's chart (amzdb.py sv_stats, tools/sv-history.sh), never Cerebro's
  # 30-day number as is. A judge-approved phrase waits for it before Amazon (an average of 800 or less is filtered); a
  # would-be winner's other names get it for the list under the card. A failed fetch: once a run. A 429 from
  # Helium (charts asked too fast) keeps what was read and rests the chart until state/pause-helium-chart.
  local kws=() q out f wait
  [ "$(cat "$A/state/pause-helium-chart" 2>/dev/null || echo 0)" -gt "$(date +%s)" ] 2>/dev/null && return 1
  while IFS= read -r q; do [ -n "$q" ] && kws+=("$q"); done <<< "$(db to-sv 20)"
  [ ${#kws[@]} -gt 0 ] && once "sv:${kws[0]}" || return 1
  out=$("$A/tools/sv-history.sh" "${kws[@]}" 2>&1)
  wait=$(sed -n 's/^OK .* limited=\([0-9]*\).*/\1/p' <<< "$out" | tail -1)
  [ -n "$wait" ] && { echo $(( $(date +%s) + wait )) > "$A/state/pause-helium-chart"; log "$ROLE sv-history: 429, chart rests ${wait}s"; }
  f=$(sed -n 's/^OK \([^ ]*\) .*/\1/p' <<< "$out" | tail -1)
  if [ -z "$f" ]; then
    log "$ROLE sv-history: $(tail -c 300 <<< "$out" | tr '\n' ' ')"
    grep -q '^HUMAN' <<< "$out" && notify "Helium/Cerebro محتاج حد يكمّل في متصفح البوت (amzhunter sv-history)" "$out"
    return 1
  fi
  log "$ROLE $(db sv-apply "$f")"
}

names_read() {   # other names' Amazon pages -> Sol: which listings sell the product of the phrase. Up to 4 side by side.
  local p q f s n=0 pos
  : > "$T/nread.tsv"
  while IFS=$'\t' read -r p q w; do
    f="$A/serp/$(slug "$q").json"
    [ -n "$q" ] && fresh_serp "$f" || continue
    s="$T/nread-$(slug "$p")--$(slug "$q")"; once "$s" || continue
    { cat "$A/prompts/serp.md"
      printf '\nThe page below is the Amazon search for SEARCHED, another name shoppers use for the product of PHRASE:'
      printf ' the competitors are the results that sell the product of PHRASE.\n'
      [ -n "$w" ] && printf 'The product of PHRASE (a look-alike that is not it is no competitor): %s\n' "$w"
      printf 'PHRASE: %s\nSEARCHED: %s\nRESULTS:\n' "$p" "$q"
      db titles "$f"; } > "$s.prompt"
    ask "$s.json" "$NREAD" "$s.prompt" $(shots "$f") > /dev/null &
    printf '%s\t%s\t%s\t%s\n' "$p" "$q" "$f" "$s.json" >> "$T/nread.tsv"
    n=$((n + 1)); [ $n -ge 4 ] && break
  done <<< "$(db to-names-search)"
  [ $n -gt 0 ] || return 1
  wait
  while IFS=$'\t' read -r p q f s; do
    pos=$(/usr/bin/python3 -c 'import json,sys
print(",".join(str(x) for x in json.load(open(sys.argv[1])).get("positions") or []) or "none")' "$s" 2>/dev/null) || continue
    db name-read "$p" "$q" "$f" "$pos" >> "$A/state/models.log"
  done < "$T/nread.tsv"
  rm -f "$T"/nread-*
  paused && quiet
  return 0
}

pick() {   # winners with no Amazon photo: DeepSeek picks the web picture that shows the product
  local p url j s n got did=1
  while IFS=$'\t' read -r p url; do
    j="$A/images/$(slug "$p")-web.json"
    [ -n "$p" ] && [ -z "$url" ] && [ -s "$j" ] || continue   # an Amazon photo wins over an old web search (2026-12-08)
    s="$T/pick-$(slug "$p")"; once "$s" || continue
    { cat "$A/prompts/pick.md"; printf '\nPHRASE: %s\nPICTURES:\n' "$p"
      /usr/bin/python3 -c 'import json,sys
for c in json.load(open(sys.argv[1])).get("candidates", []): print(c["n"], c.get("title", "")[:100])' "$j"; } > "$s.prompt"
    ask "$s.json" "$PICK" "$s.prompt" $(shots "$j") || continue
    url=$(/usr/bin/python3 -c 'import json,sys; n = str(json.load(open(sys.argv[2])).get("n", 0))
print(next((c["img"] for c in json.load(open(sys.argv[1]))["candidates"] if str(c["n"]) == n), ""))' "$j" "$s.json" 2>/dev/null)
    got=""; [ -n "$url" ] && got=$("$A/tools/fetch-image.sh" "$url" "$A/images/$(slug "$p").jpg" 2>/dev/null | sed -n 's/^IMAGE //p')
    db set-image "$p" "$got"; rm -f "$s".*; did=0
  done <<< "$(db need-image)"
  return $did
}

vision() {   # up to 4 pages -> Sol reads the screenshots, the calls side by side. A phrase one read would pass
  # gets a second, independent read, and every position either read picked counts (owner, 2026-12-06: the seller
  # count must not be wrong). Second reads go first.
  local p f s n=0
  : > "$T/vision-batch.tsv"; rm -f "$T"/vision-*.json
  while IFS=$'\t' read -r p f; do
    [ -n "$p" ] && [ -s "$f" ] || continue
    s="$T/vision-$(slug "$p")"; once "$s.2" || continue
    { cat "$A/prompts/serp.md"; printf '\nPHRASE: %s\nRESULTS:\n' "$p"; db titles "$f"; } > "$s.prompt"
    ask "$s.json" "$VISION2" "$s.prompt" $(shots "$f") > /dev/null &
    printf '%s\t%s\n' "$p" "$f" >> "$T/vision-batch.tsv"
    n=$((n + 1)); [ $n -ge 4 ] && break
  done <<< "$(db to-recheck)"
  while [ $n -lt 4 ] && IFS= read -r p; do
    f="$A/serp/$(slug "$p").json"
    [ -n "$p" ] && fresh_serp "$f" || continue
    [ -n "$(db prefilter "$p" "$f")" ] && continue   # 20+ matching titles: a sure fail, no model needed
    s="$T/vision-$(slug "$p")"; once "$s" || continue
    { cat "$A/prompts/serp.md"; printf '\nPHRASE: %s\nRESULTS:\n' "$p"; db titles "$f"; } > "$s.prompt"
    ask "$s.json" "$VISION1" "$s.prompt" $(shots "$f") > /dev/null &
    printf '%s\t%s\n' "$p" "$f" >> "$T/vision-batch.tsv"
    n=$((n + 1))
  done <<< "$(db to-check 1000)"
  [ $n -gt 0 ] || return 1
  wait
  /usr/bin/python3 -c 'import json,sys
items = []
for f in sys.argv[1:]:
    try: items.append(json.load(open(f)))
    except Exception: pass
print(json.dumps({"items": items}))' "$T"/vision-*.json | db serp-apply "$T/vision-batch.tsv" --hold >> "$A/state/models.log"
  rm -f "$T"/vision-*
  paused && quiet
  return 0
}

case "$ROLE" in
judge)   # new phrases -> GLM-5.3 in JUDGE_LANES lanes side by side, 25 phrases a call, each lane's calls one after another,
         # every call's verdicts saved the moment it lands. Until 2026-12-07 a batch was 4 calls and waited on the slowest
         # (GLM: ~300 s a call, up to 925 s). 8 lanes since 2026-12-07 (to speed the search up): the judge, ~450 phrases an hour
         # at 4, was the whole pipeline's limit once the 3-month average dropped ~85% of what it approved. OpenCode Go gave
         # no 429 in two days at 4; a 429 pauses GLM and the chain goes on (Sonnet, then Sol).
  lock; paused && quiet; rm -f "$T/once-$ROLE"; DEADLINE=$((SECONDS + ${AMZ_RUN_SECONDS:-2400}))   # Hermes stops a script after 1 h
  LANES=${JUDGE_LANES:-8}
  while [ $SECONDS -lt $DEADLINE ]; do
    names && continue   # a would-be winner waits on its names: before new phrases
    b=$(db to-judge $((LANES * 50))) || alert "قاعدة البيانات مش بترد (to-judge)" "$b"
    [ "$b" = "[]" ] && quiet
    rm -f "$T"/judge-*
    printf '%s' "$b" | /usr/bin/python3 -c 'import json,os,sys
p = json.load(sys.stdin)
for k, i in enumerate(range(0, len(p), 25)):   # call k goes to lane k % lanes
    open(os.path.join(sys.argv[1], "judge-%d-%02d.part" % (k % int(sys.argv[2]) + 1, k)), "w").write(json.dumps(p[i:i + 25]) + "\n")' "$T" "$LANES"
    for lane in $(seq 1 $LANES); do
      ( for part in "$T"/judge-$lane-*.part; do
          [ -e "$part" ] || continue
          f=${part%.part}; { cat "$A/prompts/judge.md"; cat "$part"; } > "$f.prompt"
          ask "$f.json" "$JUDGE" "$f.prompt" > /dev/null; r=$?
          [ $r -eq 3 ] && break       # every judge model is in a pause
          [ $r -eq 0 ] || continue    # a reply with no JSON: those phrases wait for the next run
          out=$(db judge "$f.json" 2>&1); log "judge: $out"; echo "$out" >> "$T/judge-out"
        done ) &
    done
    wait; paused && quiet
    grep -qv "ok=0 rejected=0" "$T/judge-out" 2>/dev/null || quiet   # no reply named any of the phrases
  done
  quiet ;;

hunter)   # the image work, until none is left: final reviews first (a report goes out), then photos, then pages
  lock; paused && quiet; rm -f "$T/once-$ROLE"; DEADLINE=$((SECONDS + ${AMZ_RUN_SECONDS:-3000}))
  while [ $SECONDS -lt $DEADLINE ]; do
    review || pick || names_read || vision || quiet
  done
  quiet ;;

amazon)  # Amazon US page 1 for every phrase waiting a check. A page that needs a person (exit 2): the network hook
         # resets, and the role waits 15 min (state/amazon-wait counts the tries).
  lock; rm -f "$T/once-$ROLE"; DEADLINE=$((SECONDS + 3000))   # Hermes stops a script after 1 h
  B="$A/state/amazon-wait"
  [ -n "$(find "$B" -mmin -15 2>/dev/null)" ] && quiet
  browser_up; tried=""; first=1
  while [ $SECONDS -lt $DEADLINE ]; do
    svfill   # the judge's approved phrases get their average here, right before Amazon (2026-12-07: in the judge
             # role it waited for the end of a 10-20 min batch while Amazon sat idle with 34 phrases approved)
    while IFS=$'\t' read -r q qs; do   # a would-be winner of 3+ words: Amazon's search suggestions for its shorter endings
      [ -n "$q" ] || continue          # (candidates for its other names, 2026-12-08); a failed lookup gives none
      IFS='|' read -ra pre <<< "$qs"
      for x in "${pre[@]}"; do "$A/tools/amazon-suggest.sh" "$x" 2>/dev/null; done |
        /usr/bin/python3 -c 'import json,sys; print(json.dumps([l.strip() for l in sys.stdin if l.strip()]))' | db suggest-apply "$q" -
    done <<< "$(db to-suggest)"
    p=""
    while IFS= read -r q; do   # the next phrase with no page from today (one try per run for a failing one)
      [ -n "$q" ] || continue
      printf '%s\n' "$tried" | grep -Fxq -- "$q" && continue
      fresh_serp "$A/serp/$(slug "$q").json" && continue
      p=$q; break
    done <<< "$(db to-names-search | cut -f2 | awk '!s[$0]++'; db to-check 1000)"   # a winner's other names first
    [ -n "$p" ] || quiet
    # 30-60 s apart (45-90 until 2026-12-07); state/amazon-serp.log has one line per page
    [ $first -eq 1 ] || sleep $(( ${AMZ_GAP_MIN:-30} + RANDOM % ${AMZ_GAP_RAND:-30} )); first=0
    tried+="$p"$'\n'
    out=$("$A/tools/amazon-serp.sh" "$p" 2>&1); rc=$?
    f=$(printf '%s\n' "$out" | sed -n 's/^SERP \([^ ]*\) .*/\1/p' | tail -1)
    if [ $rc -eq 0 ] && [ -n "$f" ]; then
      rm -f "$B"; db prefilter "$p" "$f" >/dev/null
      printf '%s %s\n' "$(date '+%F %T')" "$(grep '^SERP ' <<< "$out" | tail -1 | sed 's|^SERP [^ ]*/||')" >> "$A/state/amazon-serp.log"
    elif [ $rc -eq 2 ]; then
      echo $(( $(cat "$B" 2>/dev/null || echo 0) + 1 )) > "$B"
      hook net-reset
      quiet
    else
      printf '%s %s: %s\n' "$(date '+%F %T')" "$p" "$(printf '%s\n' "$out" | tail -2 | tr '\n' ' ')" >> "$A/state/serp-failed.txt"
    fi
  done
  quiet ;;

images)  # the finished niche reports go out; every winner gets a photo: Amazon's (the one the vision read named) or,
         # when none, web image results for the hunter's PICK task
  lock
  for f in "$A/state/send"/*.json; do
    [ -e "$f" ] || continue
    /usr/bin/python3 "$A/tg.py" < "$f" 2> "$A/state/tg.err" && { rm -f "$f"; continue; }
    alert "تليجرام رفض تقرير نيش $(basename "$f" .json)، هيتبعت تاني الدورة الجاية" "$(tail -c 300 "$A/state/tg.err")"
  done
  need=$(db need-image)
  [ -n "$need" ] || quiet
  browser_up
  while IFS=$'\t' read -r p url; do
    [ -n "$p" ] || continue
    got=""; [ -n "$url" ] && got=$("$A/tools/fetch-image.sh" "$url" "$A/images/$(slug "$p").jpg" 2>/dev/null | sed -n 's/^IMAGE //p')
    [ -n "$got" ] && { db set-image "$p" "$got"; continue; }   # Amazon's photo first, even with an old web search
    [ -s "$A/images/$(slug "$p")-web.json" ] && continue   # waiting for the hunter's PICK
    j=$("$A/tools/product-image.sh" "$p" 2>&1 | sed -n 's/^IMAGES \([^ ]*\) .*/\1/p' | tail -1)
    [ -n "$j" ] || db set-image "$p" ""   # the card goes out with "(no photo found)"
  done <<< "$need"
  quiet ;;

cerebro)  # first the reverse-ASIN keywords of every would-be winner (it waits on them), then the next niche: read its
          # whole Cerebro table (every keyword with any search) and import it (seeds first, then mined niches); amzdb only
          # hands one out while fewer than BACKLOG_MAX phrases wait
  # The owner (2026-12-15): at most 50 Cerebro searches in any 24 hours (tools/cerebro-left.sh; _run.sh refuses the
  # 51st with WAIT, exit 3). A WAIT, or Helium's own "Not enough uses", rests the role until state/pause-cerebro.
  [ "$(cat "$A/state/pause-cerebro" 2>/dev/null || echo 0)" -gt "$(date +%s)" ] 2>/dev/null && quiet
  lock; browser_up; DEADLINE=$((SECONDS + 2400))
  while IFS=$'\t' read -r p asins; do
    [ -n "$p" ] || continue
    # two phrases of one product share their competitors: one Cerebro search a day serves both (2026-12-17: the same
    # two ASINs were searched twice, 18 s apart)
    csv=$(awk -F'\t' -v a="$asins" -v from=$(($(date +%s) - 86400)) '$1 > from && $2 == a { f = $3 } END { print f }' \
      "$A/state/asin-csv.tsv" 2>/dev/null)
    if [ -n "$csv" ] && [ -f "$csv" ]; then db asin-import "$p" "$csv" >/dev/null; continue; fi
    out=$("$A/tools/cerebro-asin.sh" "$asins" 2>&1); rc=$?
    [ $rc -eq 3 ] && { rest_cerebro "$out"; quiet; }
    [ $rc -eq 2 ] && alert "Helium/Cerebro محتاج حد يكمّل في متصفح البوت (amzhunter cerebro-export)" "$out"
    f="$T/asin-$(slug "$p")"; n=$(cat "$f" 2>/dev/null || echo 0)
    if [ $rc -ne 0 ] && [ "$n" -lt 2 ]; then echo $((n + 1)) > "$f"; continue; fi   # 3 tries, then the titles only
    rm -f "$f"; csv=$(sed -n 's/^CSV \([^ ]*\) .*/\1/p' <<< "$out" | tail -1)
    [ -n "$csv" ] && printf '%s\t%s\t%s\n' "$(date +%s)" "$asins" "$csv" >> "$A/state/asin-csv.tsv"
    db asin-import "$p" "$csv" >/dev/null
  done <<< "$(db to-asin)"
  while [ $SECONDS -lt $DEADLINE ]; do   # niche after niche while amzdb hands one out (2026-12-07: to speed the search up)
    out=$(bash "$S/amz-cerebro-pre.sh" 2>&1)
    grep -q '^WAIT' <<< "$out" && { rest_cerebro "$out"; break; }
    if ! grep -q '"wakeAgent": false' <<< "$out"; then
      n=$(sed -n 's/^NICHE: //p' <<< "$out" | head -1)
      [ -n "$n" ] && db niche-fail "$n" "$(tail -c 150 <<< "$out" | tr '\n' ' ')" >/dev/null   # back to the queue; failed after 3 tries
      grep -q '^EXIT: 2' <<< "$out" &&
        alert "Helium/Cerebro محتاج حد يكمّل في متصفح البوت (amzhunter cerebro-export)" "$out"
      break
    fi
    grep -q '^niche=' <<< "$out" && rm -f "$A/state/helium-down"
    grep -q '^niche=' <<< "$out" || break   # nothing handed out: backlog full, a niche still averaging, or queue empty
  done
  quiet ;;
esac
quiet
