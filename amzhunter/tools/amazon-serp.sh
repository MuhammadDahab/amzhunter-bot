#!/bin/bash
# amazon-serp.sh "<phrase>" -> SERP <json> organic=<n> sponsored=<m> deliver_to=<text>
[ -n "$1" ] || { echo 'ERROR: usage: amazon-serp.sh "<phrase>"'; exit 1; }
slug=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g')
out=$HOME/amzhunter/serp/$slug.json
# an install may fetch page 1 another way, such as a search API: config/hooks/amazon-page.sh "<phrase>" <out.json> writes the same JSON
# and prints the same SERP line. When it fails (key locked, uses spent, network) the browser does the page, and the log says why.
h=$HOME/amzhunter/config/hooks/amazon-page.sh
[ -x "$h" ] || { [ -s "$HOME/amzhunter/.secrets/serpapi.env" ] && h=$HOME/amzhunter/tools/serpapi-page.sh; }   # a SerpApi key in .secrets is enough
if [ -x "$h" ]; then
  r=$("$h" "$1" "$out" 2>&1) && grep '^SERP ' <<< "$r" && exit 0
  printf '%s amazon-page hook: %s\n' "$(date '+%F %T')" "$(tail -c 200 <<< "$r" | tr '\n' ' ')" >> "$HOME/amzhunter/state/models.log"
fi
exec $HOME/amzhunter/tools/_run.sh amazon-serp "$(jq -nc --arg phrase "$1" --arg out "$out" '{phrase:$phrase,out:$out}')"
