#!/bin/bash
# cerebro-pull pre-run: claim the next niche, read its filtered Cerebro table (no Export), import it.
# Success -> {"wakeAgent": false} (no model call). Failure -> details for the agent.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
A="$HOME/amzhunter"; DB="/usr/bin/python3 $A/amzdb.py"
read -r left _ < <("$A/tools/cerebro-left.sh")   # no niche is claimed once the day's 50 searches are made (owner, 2026-12-15)
[ "${left:-0}" -gt 0 ] || { echo '{"wakeAgent": false}'; exit 0; }
niche=$($DB next-niche) || { echo "ERROR: amzdb.py next-niche failed"; exit 0; }
[ -z "$niche" ] && { echo '{"wakeAgent": false}'; exit 0; }
out=$("$A/tools/cerebro-export.sh" "$niche" 2>&1); rc=$?
# WAIT (exit 3): no search was made (the day's 50, or Helium's uses spent): the niche goes back to the queue untouched
[ $rc -eq 3 ] && { $DB requeue "$niche" >/dev/null; printf '%s\n' "$out" | grep '^WAIT'; echo '{"wakeAgent": false}'; exit 0; }
csv=$(printf '%s\n' "$out" | sed -n 's/^CSV \(.*\) rows=[0-9]*$/\1/p' | tail -1)
total=$(printf '%s\n' "$out" | sed -n 's/^TOTAL \([0-9]*\)$/\1/p' | tail -1)
if [ $rc -eq 0 ] && [ -n "$csv" ] && sum=$($DB import "$niche" "$csv" $total 2>&1); then
  echo "$sum"; echo '{"wakeAgent": false}'; exit 0
fi
echo "NICHE: $niche"
echo "EXIT: $rc"
printf '%s\n' "$out" | tail -20
[ -n "${sum:-}" ] && echo "IMPORT: $sum"
exit 0
