#!/bin/bash
# amazon-suggest.sh "<prefix>" -> Amazon US search suggestions for the prefix, one a line (what shoppers type after it)
[ -n "$1" ] || { echo 'ERROR: usage: amazon-suggest.sh "<prefix>"' >&2; exit 1; }
[ -f "$HOME/amzhunter/config/network.env" ] && . "$HOME/amzhunter/config/network.env"
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
curl -sS -m 20 --fail ${AMZ_CURL_OPTS:-} -A "$UA" -G "https://completion.amazon.com/api/2017/suggestions" \
  --data-urlencode "prefix=$1" --data-urlencode "mid=ATVPDKIKX0DER" --data-urlencode "alias=aps" --data-urlencode "limit=11" \
  --data-urlencode "suggestion-type=KEYWORD" --data-urlencode "lop=en_US" --data-urlencode "site-variant=desktop" --data-urlencode "version=3" |
  /usr/bin/python3 -c 'import json,sys
for s in json.load(sys.stdin).get("suggestions", []): print(s.get("value", ""))'
