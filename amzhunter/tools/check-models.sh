#!/bin/bash
# check-models.sh: one real call to every model in config/models.env, each once. JUDGE and NAMES models add 2 + 3;
# page readers (VISION1, VISION2, NREAD, REVIEW, PICK) name the colour of a red test picture, which proves they see images.
# One line per step entry; exit 1 when a step has no working model (a failed backup model is only a warning).
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
A="${AMZ_HOME:-$HOME/amzhunter}"   # AMZ_HOME: check a copy that is not installed
[ -f "$A/config/models.env" ] || { echo "FAIL config/models.env missing: python3 $A/tools/models-setup.py <providers>"; exit 1; }
. "$A/config/models.env"
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
/usr/bin/python3 - "$d/red.png" <<'PY'
import struct, sys, zlib
w = h = 64
chunk = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(b"".join(b"\0" + b"\xdd\x11\x11" * w for _ in range(h)))) + chunk(b"IEND", b""))
PY
echo 'What is 2 + 3? Reply with only this JSON: {"sum": <number>}' > "$d/text"
echo 'What colour is this picture? Reply with only this JSON: {"colour": "<one word>"}' > "$d/image"
bad=0
for step in VISION1 VISION2 NREAD REVIEW PICK JUDGE NAMES; do
  kind=image; want=red; case $step in JUDGE|NAMES) kind=text; want=5 ;; esac
  good=0
  while IFS= read -r entry; do
    read -r p m e <<< "$entry"; [ -n "$m" ] || continue
    key="$d/$p-$m-$e-$kind"
    if [ ! -e "$key" ]; then
      t=$SECONDS; set -- "$d/$kind"; [ $kind = image ] && set -- "$d/image" "$d/red.png"
      out=$(AMZ_EFFORT=$([ "$e" = - ] || echo "$e") "$A/tools/amz-ask.sh" "$p" "$m" "$@" 2> "$d/err")
      if grep -qi "$want" <<< "$out"; then echo "OK ($((SECONDS - t))s)" > "$key"
      else   # the reason first: a spent plan and when it resets, a missing login, else the end of the error
        why=$(grep -oiE "usage limit[^.(]*(\([^)]*\))?|resets in [0-9dhms ]+|not logged in[^.]*|invalid api key|unauthorized" "$d/err" | head -2 | tr '\n' ' ')
        echo "FAIL ${why:-$(tail -c 200 "$d/err" | tr '\n' ' ')} ${out:0:80}" > "$key"; fi
    fi
    r=$(cat "$key"); echo "$step: $p $m $e -> $r"
    case $r in OK*) good=1 ;; esac
  done <<< "$(tr ';' '\n' <<< "${!step}")"
  [ $good = 1 ] || { echo "FAIL $step: no model in its chain works"; bad=1; }
done
exit $bad
