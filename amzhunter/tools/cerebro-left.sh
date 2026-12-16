#!/bin/bash
# cerebro-left.sh -> "<Cerebro searches left> <epoch the next one is free>". The owner (2026-12-15): the bot makes at most
# CEREBRO_PER_DAY (50) Cerebro searches (by keyword or by ASIN) in any 24 hours, so it never spends the Diamond plan's
# uses (they ran out on 2026-12-15 after ~370 in a day). A rolling 24 hours holds whatever time of day Helium resets.
# The browser tools write one line per search Helium accepted to state/cerebro-searches.log ("<epoch> <what>").
log=$HOME/amzhunter/state/cerebro-searches.log; max=${CEREBRO_PER_DAY:-50}; now=$(date +%s)
[ -f "$log" ] || { echo "$max $now"; exit 0; }
awk -v from=$((now - 86400)) -v max="$max" -v now="$now" '$1 > from { t[++n] = $1 }
  END { if (n < max) print max - n, now; else print 0, t[n - max + 1] + 86400 }' "$log"
