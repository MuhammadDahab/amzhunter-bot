#!/bin/bash
# cerebro-keywords.sh "<phrase>" -> TOTAL <n> + CSV <path> rows=<n>: Cerebro's keywords for the phrase itself (any
# search volume, the first 2 pages): the candidates for the other names of a two-word product (owner, 2026-12-08)
[ -n "$1" ] || { echo 'ERROR: usage: cerebro-keywords.sh "<phrase>"'; exit 1; }
T=$HOME/amzhunter/tools
ok=$("$T/helium-ensure.sh"); rc=$?
[ $rc -eq 0 ] || { echo "$ok"; exit $rc; }
slug=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g')
out=$HOME/amzhunter/exports/kw-${slug}_$(date +%Y%m%d-%H%M).csv
LOCK=cerebro-export exec "$T/_run.sh" cerebro-export "$(jq -nc --arg keyword "$1" --arg out "$out" \
  '{keyword: $keyword, out: $out, filters: [["Search Volume|Min", "1"]], pages: 2}')"
