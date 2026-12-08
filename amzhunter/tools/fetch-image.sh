#!/bin/bash
# fetch-image.sh <url> <out-file> -> IMAGE <file>   صورة واحدة (حد 10MB / 30 ثانية)
# AMZ_CURL_OPTS في config/network.env (اختياري): options زيادة لـ curl في التسطيبة دي
# webp/avif بيتحوّل jpg بـ sips (الاسم بيتغيّر لـ .jpg)؛ أي حاجة مش صورة = ERROR
url=$1; out=$2
[ -n "$url" ] && [ -n "$out" ] || { echo 'ERROR: usage: fetch-image.sh <url> <out-file>'; exit 1; }
mkdir -p "$(dirname "$out")"
[ -f "$HOME/amzhunter/config/network.env" ] && . "$HOME/amzhunter/config/network.env"
tmp=$(mktemp /tmp/fetch-image.XXXXXX); trap 'rm -f "$tmp"' EXIT
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
err=$(curl -sS -L --fail ${AMZ_CURL_OPTS:-} -A "$UA" -H 'Accept: image/avif,image/webp,image/apng,image/*,*/*;q=0.8' \
  --max-time 30 --max-filesize 10485760 -o "$tmp" "$url" 2>&1) || { echo "ERROR: download failed: ${err:0:200}"; exit 1; }
[ "$(stat -f%z "$tmp")" -le 10485760 ] || { echo 'ERROR: image is bigger than 10 MB'; exit 1; }
mime=$(file -b --mime-type "$tmp")
# file 5.41 مابيعرفش avif ساعات: نبص على الـ magic bytes (ftypavif / ftypavis)
[ "$mime" = image/avif ] || head -c 12 "$tmp" | grep -qa 'ftypavi[fs]' && mime=image/avif
case $mime in
  image/jpeg|image/png|image/gif) mv "$tmp" "$out" ;;
  image/webp|image/avif|image/heic|image/tiff|image/bmp)
    out=${out%.*}.jpg
    sips -s format jpeg "$tmp" --out "$out" >/dev/null 2>&1 || { echo "ERROR: could not convert $mime to jpg"; exit 1; } ;;
  *) echo "ERROR: not an image ($mime)"; exit 1 ;;
esac
echo "IMAGE $out"
