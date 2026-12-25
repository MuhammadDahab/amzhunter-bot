#!/bin/bash
# helium-wait.sh "<helium-ensure output>" -> the WAIT line of a Cerebro tool when Helium is not ready. No search was made, so the
# niche goes back to the queue with no attempt counted (owner, 2026-12-25: an ended plan would have failed niche after niche).
# A login or a plan a person must fix (HUMAN, or another plan than ours) rests half an hour, anything else 5 minutes.
line=$(grep -E '^(HUMAN|ERROR|WAIT)' <<< "$1" | tail -1); s=300 who=""
grep -qE '^HUMAN|is on the "[A-Z]' <<< "$line" && s=1800 who=" needs a person"
echo "WAIT: Helium$who: ${line:0:250} until=$(( $(date +%s) + s ))"
