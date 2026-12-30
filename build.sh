#!/bin/bash
# BatteryBar.app paketini derler.  Kullanım: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "Bu betik macOS'ta çalıştırılmalı." >&2
  exit 1
fi

swift build -c release --product BatteryBar
app="dist/BatteryBar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/BatteryBar" "$app/Contents/MacOS/BatteryBar"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>BatteryBar</string>
  <key>CFBundleExecutable</key><string>BatteryBar</string>
  <key>CFBundleIdentifier</key><string>local.batterybar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>CFBundleDevelopmentRegion</key><string>tr</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Tarayıcındaki açık sekmeleri listelemek ve seçtiğine geçmek için.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"

if [[ "${1:-}" == "--install" ]]; then
  # Çalışan eski sürüm kapanmadan yenisini açma.
  pkill -x BatteryBar || true
  for _ in {1..20}; do pgrep -x BatteryBar >/dev/null || break; sleep 0.2; done
  rm -rf /Applications/BatteryBar.app
  cp -R "$app" /Applications/
  # Erişilebilirlik izni imzaya bağlıdır; yeni derlemede eski kayıt geçersiz kalır. BatteryBar'ınkini temizle.
  tccutil reset Accessibility local.batterybar >/dev/null 2>&1 || true
  # macOS, yeni kapanmış uygulamayı bazen ilk denemede açmaz.
  for _ in 1 2 3; do
    open /Applications/BatteryBar.app || true
    sleep 2
    if pgrep -x BatteryBar >/dev/null; then
      echo "Kuruldu ve çalışıyor: /Applications/BatteryBar.app"
      exit 0
    fi
  done
  echo "Kuruldu ama açılamadı: /Applications/BatteryBar.app" >&2
  exit 1
else
  echo "Hazır: $app"
fi
