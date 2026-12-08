#!/bin/bash
# amazon-serp.sh "<phrase>" -> SERP <json> organic=<n> sponsored=<m> deliver_to=<text>
[ -n "$1" ] || { echo 'ERROR: usage: amazon-serp.sh "<phrase>"'; exit 1; }
slug=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g')
out=$HOME/amzhunter/serp/$slug.json
exec $HOME/amzhunter/tools/_run.sh amazon-serp "$(jq -nc --arg phrase "$1" --arg out "$out" '{phrase:$phrase,out:$out}')"
