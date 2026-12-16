#!/bin/bash
# sv-history.sh "<phrase>" ["<phrase>" ...] -> OK <json> n=<phrases with history>   (Amazon US، بعد helium-ensure)
# الملف: {phrase: [{month:"YYYY-MM", sv:N}, ...]} ؛ sv = متوسط نقط الشارت الأسبوعية في الشهر، وكلمة من غير داتا = []
[ $# -gt 0 ] || { echo 'ERROR: usage: sv-history.sh "<phrase>" ["<phrase>" ...]'; exit 1; }
T=$HOME/amzhunter/tools
ok=$("$T/helium-ensure.sh"); rc=$?
[ $rc -eq 0 ] || { echo "$ok"; exit $rc; }
out=$HOME/amzhunter/exports/sv-history_$(date +%Y%m%d-%H%M%S).json
exec "$T/_run.sh" sv-history "$(jq -nc --arg out "$out" '{phrases:$ARGS.positional,out:$out}' --args -- "$@")"   # --: a phrase like "- squishies" is not a jq option
