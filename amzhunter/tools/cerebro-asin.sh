#!/bin/bash
# cerebro-asin.sh "<ASIN,ASIN,...>" [min_sv=100] [max_rows=200] -> TOTAL <n> + CSV <path> rows=<n>
# Cerebro reverse-ASIN (Amazon US، لحد 10 ASINs)، بعد helium-ensure، على space وقفل cerebro-export
T=$HOME/amzhunter/tools
asins=$(printf '%s' "$1" | tr 'a-z' 'A-Z' | tr -d ' ')
min=${2:-100}; max=${3:-200}
IFS=, read -ra list <<< "$asins"
[ ${#list[@]} -ge 1 ] && [ ${#list[@]} -le 10 ] || { echo 'ERROR: usage: cerebro-asin.sh "<ASIN,ASIN,...>" [min_sv] [max_rows] (1 to 10 ASINs)'; exit 1; }
for a in "${list[@]}"; do [[ $a =~ ^[A-Z0-9]{10}$ ]] || { echo "ERROR: bad ASIN \"$a\" (need 10 letters/digits, e.g. B0XXXXXXXX)"; exit 1; }; done
[[ $min =~ ^(0|[1-9][0-9]*)$ && $max =~ ^[1-9][0-9]*$ ]] || { echo 'ERROR: min_sv and max_rows must be whole numbers'; exit 1; }
ok=$("$T/helium-ensure.sh"); rc=$?
[ $rc -eq 0 ] || { "$T/helium-wait.sh" "$ok"; exit 3; }   # no search was made: a wait, never a failed niche
out=$HOME/amzhunter/exports/asin-${list[0]}_$(date +%Y%m%d-%H%M).csv
LOCK=cerebro-export exec "$T/_run.sh" cerebro-asin "$(jq -nc --arg a "$asins" --arg out "$out" --argjson min "$min" --argjson max "$max" \
  '{asins: ($a | split(",") | map(select(. != ""))), out: $out, min_sv: $min, max_rows: $max}')"
