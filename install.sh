#!/bin/bash
# install.sh: puts the bot in ~/amzhunter, its role scripts in the Hermes profile "amzhunter", and adds the 5 cron jobs.
# Safe to run again: it never overwrites .secrets/ or data/, and skips jobs that already exist.
set -e
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
cd "$(dirname "$0")"
command -v hermes >/dev/null || { echo "Install Hermes Agent first"; exit 1; }
command -v jq >/dev/null || { echo "Install jq first: brew install jq"; exit 1; }

P="$HOME/.hermes/profiles/amzhunter"; A="$HOME/amzhunter"
[ -d "$P" ] || hermes profile create amzhunter
mkdir -p "$A/.secrets" "$A/data" "$A/config" "$P/scripts"
# -U: a new file, never written over the old one: a role still running the old amz-step.sh keeps reading it intact
(cd amzhunter && tar cf - --exclude scripts .) | (cd "$A" && tar xUf -)
(cd amzhunter/scripts && tar cf - .) | (cd "$P/scripts" && tar xUf -)
chmod +x "$A"/tools/*.sh "$P"/scripts/*.sh
[ -e "$A/.secrets/helium.json" ] || cp setup/helium.json.example "$A/.secrets/helium.json"
chmod 700 "$A/.secrets"; chmod 600 "$A/.secrets"/*.json

have=$(hermes -p amzhunter cron list 2>/dev/null || true)
for job in "hunter 2m" "judge 5m" "amazon 2m" "images 2m" "cerebro 5m"; do
  set -- $job
  grep -q "amz-$1\$" <<<"$have" && { echo "exists: amz-$1"; continue; }
  hermes -p amzhunter cron create "every $2" --name "amz-$1" --script "amz-step-$1.sh" --no-agent --deliver local
done
/usr/bin/python3 "$A/amzdb.py" stats >/dev/null && echo "OK: database ready at $A/data/amzhunter.db"
echo "Next: INSTALL.md from step 3 (Helium), then models-setup.py, Telegram and tools/doctor.sh."
