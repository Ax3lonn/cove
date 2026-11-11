#!/bin/zsh
# Cove.app paketini Xcode olmadan üretir: swift build + Info.plist + ad-hoc imza.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Cove.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Cove "$APP/Contents/MacOS/Cove"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Cove.icns "$APP/Contents/Resources/Cove.icns"
# Kalıcı sertifika varsa onunla imzala (izinler derlemeler arasında korunur), yoksa ad-hoc
if security find-identity -p codesigning 2>/dev/null | grep -q "Cove Gelistirici"; then
  codesign --force --deep --sign "Cove Gelistirici" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
echo "Hazır: $PWD/$APP"

# --kur: derlenen uygulamayı /Applications'a koy ve yeniden başlat (aynı imza, izinler korunur)
if [[ "${1:-}" == "--kur" ]]; then
  pkill -f "Cove.app/Contents/MacOS/Cove" || true
  sleep 1
  rm -rf /Applications/Cove.app.tmp
  ditto "$APP" /Applications/Cove.app.tmp
  rm -rf /Applications/Cove.app
  mv /Applications/Cove.app.tmp /Applications/Cove.app
  open /Applications/Cove.app
  echo "Kuruldu: /Applications/Cove.app"
fi
