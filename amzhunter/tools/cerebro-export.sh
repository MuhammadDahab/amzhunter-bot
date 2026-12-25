#!/bin/bash
# cerebro-export.sh "<keyword>" -> CSV <path> rows=<n>   (Amazon US، بعد helium-ensure)
[ -n "$1" ] || { echo 'ERROR: usage: cerebro-export.sh "<keyword>"'; exit 1; }
T=$HOME/amzhunter/tools
ok=$("$T/helium-ensure.sh"); rc=$?
[ $rc -eq 0 ] || { "$T/helium-wait.sh" "$ok"; exit 3; }   # no search was made: a wait, never a failed niche
slug=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g')
out=$HOME/amzhunter/exports/${slug}_$(date +%Y%m%d-%H%M).csv
exec "$T/_run.sh" cerebro-export "$(jq -nc --arg keyword "$1" --arg out "$out" '{keyword:$keyword,out:$out}')"
