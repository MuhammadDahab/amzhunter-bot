#!/bin/bash
# screen-ask.sh <prompt file> <png>: one look at a screen a browser tool did not expect (common.js unstick). The chain is
# SCREEN in config/models.env, else VISION1; a model amz-step has paused (state/pause-*) is skipped. Prints the JSON reply.
A="$HOME/amzhunter"; . "$A/config/models.env" 2>/dev/null
slug() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9]\{1,\}/-/g; s/^-//; s/-$//'; }
IFS=';' read -ra chain <<< "${SCREEN:-$VISION1}"
for entry in "${chain[@]}"; do
  read -r p m e <<< "$entry"; [ -n "$m" ] || continue
  [ "$(cat "$A/state/pause-$p-$(slug "$m")" 2>/dev/null || echo 0)" -gt "$(date +%s)" ] 2>/dev/null && continue
  [ "$e" = "-" ] && e=""
  AMZ_EFFORT="$e" "$A/tools/amz-ask.sh" "$p" "$m" "$1" "$2" 2>> "$A/state/unstick.log" && exit 0
done
echo "ERROR: no model answered (chain: ${SCREEN:-$VISION1})" >&2; exit 1
