#!/bin/zsh
# Resources/Cove.icns üretir (simge-ciz.swift → iconset → iconutil).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
swift scripts/simge-ciz.swift "$TMP/icon_1024.png" >/dev/null
SET="$TMP/Cove.iconset"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2)); sips -z $d $d "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/Cove.icns
cp "$TMP/icon_1024.png" Resources/Cove-1024.png
rm -rf "$TMP"
echo "Hazır: Resources/Cove.icns"
