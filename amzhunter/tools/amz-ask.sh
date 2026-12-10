#!/bin/bash
# amz-ask.py with Hermes' own python: its venv moves on every Hermes update, so it is looked up on each call
pth=$(ls -t "$HOME"/.hermes/installs/*/environments/*/venv/lib/python3*/site-packages/__editable__.hermes_agent*.pth 2>/dev/null | head -1)
[ -n "$pth" ] && exec "${pth%/lib/python3*}/bin/python3" -I "$(dirname "$0")/amz-ask.py" "$@"
# no Hermes venv (a test machine): the claude-<account> providers still work, they only call `claude -p`
case "$1" in claude-*) exec python3 -I "$(dirname "$0")/amz-ask.py" "$@" ;; esac
echo "ERROR: Hermes venv not found" >&2; exit 1
