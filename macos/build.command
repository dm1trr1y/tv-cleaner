#!/bin/bash
# Сборка TV Cleaner для macOS. Запуск: bash build.command  (или двойной щелчок)
cd "$(dirname "$0")" || exit 1
LOG="$PWD/build_log.txt"
: > "$LOG"
pause() { [ -n "$CI" ] && return; echo; read -n1 -s -r -p "Нажмите любую клавишу, чтобы закрыть окно…"; echo; }

echo "=== Сборка TV Cleaner для macOS ==="
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo
  echo "Нужны инструменты разработчика Apple (Command Line Tools)."
  echo "Сейчас откроется окно установки: нажмите «Установить» и дождитесь окончания (5–15 минут)."
  echo "Потом запустите сборку ещё раз."
  xcode-select --install >/dev/null 2>&1
  echo "NO_CLT" >> "$LOG"
  pause; exit 1
fi

APP="TVCleaner.app"
ARCH="${ARCH:-$(uname -m)}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
{ sw_vers; xcrun swiftc --version; } >> "$LOG" 2>&1

echo "Компилирую (до минуты)…"
if ! xcrun swiftc -O -parse-as-library -target "${ARCH}-apple-macos12.0" \
      -o "$APP/Contents/MacOS/TVCleaner" TVCleaner.swift >> "$LOG" 2>&1; then
  echo
  echo "Ошибка сборки. Подробности — в файле build_log.txt рядом с этим скриптом."
  echo "Последние строки:"; grep -m 15 "error:" "$LOG"
  rm -rf "$APP"
  pause; exit 1
fi

iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" >> "$LOG" 2>&1

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>TVCleaner</string>
  <key>CFBundleIdentifier</key><string>local.tvcleaner.app</string>
  <key>CFBundleName</key><string>TV Cleaner</string>
  <key>CFBundleDisplayName</key><string>TV Cleaner</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key><string>TV Cleaner подключается к телевизору в вашей домашней сети, чтобы удалить с него лишние приложения.</string>
  <key>NSBonjourServices</key>
  <array>
    <string>_adb-tls-connect._tcp</string>
    <string>_adb-tls-pairing._tcp</string>
    <string>_adb._tcp</string>
  </array>
</dict>
</plist>
PLIST

codesign --force --deep -s - "$APP" >> "$LOG" 2>&1
xattr -cr "$APP" >> "$LOG" 2>&1
echo "OK" >> "$LOG"
echo
echo "Готово: TVCleaner.app (папка $(pwd))"
if [ -z "$CI" ]; then
  echo "Можно перетащить его в «Программы». Запускаю…"
  open "$APP"
  sleep 1
fi
