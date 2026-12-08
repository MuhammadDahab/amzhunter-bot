#!/bin/bash
# amz-ask.py with Hermes' own python: its venv moves on every Hermes update, so it is looked up on each call
pth=$(ls -t "$HOME"/.hermes/installs/*/environments/*/venv/lib/python3*/site-packages/__editable__.hermes_agent*.pth 2>/dev/null | head -1)
[ -n "$pth" ] || { echo "ERROR: Hermes venv not found" >&2; exit 1; }
exec "${pth%/lib/python3*}/bin/python3" -I "$(dirname "$0")/amz-ask.py" "$@"
