#!/bin/sh
# Renders design/server-to-phone-*.svg to PNG at 2x with headless Edge (ImageMagick has no SVG delegate here).
set -e
cd "$(dirname "$0")"
python3 server-to-phone-mockup.py > /tmp/s2p-svgs.txt
EDGE='/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge'
PROFILE=$(mktemp -d)
for svg in $(cat /tmp/s2p-svgs.txt | awk '{print $1}'); do
  png="${svg%.svg}.png"
  size=$(awk -v f="$svg" '$1==f && NF==3 {print $2","$3}' /tmp/s2p-svgs.txt)
  [ -n "$size" ] || size=412,915
  "$EDGE" --headless=new --disable-gpu --hide-scrollbars --user-data-dir="$PROFILE" \
    --allow-file-access-from-files --force-device-scale-factor=2 --window-size="$size" \
    --screenshot="$png" "file://$svg" >/dev/null 2>&1
  echo "$png"
done
rm -rf "$PROFILE" /tmp/s2p-svgs.txt
