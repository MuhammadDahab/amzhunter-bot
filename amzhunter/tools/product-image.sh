#!/bin/bash
# product-image.sh "<phrase>" -> IMAGES <json> candidates=<n> shots=<m>   (صور المنتج برّه أمازون: Bing → Google → eBay)
[ -n "$1" ] || { echo 'ERROR: usage: product-image.sh "<phrase>"'; exit 1; }
slug=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g')
out=$HOME/amzhunter/images/$slug-web.json
exec $HOME/amzhunter/tools/_run.sh product-image "$(jq -nc --arg phrase "$1" --arg out "$out" '{phrase:$phrase,out:$out}')"
