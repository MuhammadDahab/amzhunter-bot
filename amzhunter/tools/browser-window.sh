#!/bin/bash
# browser-window.sh: the bot's Chromium (Windows/Linux) with a window, so a person can finish a step by hand: a Helium
# login code, a check page. It closes the headless one (same profile, same tabs come back) and opens it on screen.
# Close the window when done: the next tool run starts it headless again.
pkill -f "remote-debugging-port=${AMZ_CDP_PORT:-9333}" && sleep 2
echo "" | AMZ_HEADLESS=0 node "$HOME/amzhunter/tools/chromium.mjs" && echo "OK: the bot's browser is open on screen"
