#!/bin/zsh
# Uygulamayı kaynaktan derler. Xcode ya da komut satırı araçları yeterlidir.
set -e
cd "$(dirname "$0")"
GECICI=$(mktemp -d)
HEDEF="../Kitapçık.app"
APP="$GECICI/Kitapçık.app"
trap 'rm -rf "$GECICI"' EXIT
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -target "$(uname -m)-apple-macos13.0" -o "$APP/Contents/MacOS/Kitapcik" main.swift Metin.swift Kapak.swift Sema.swift Dizgi.swift Arayuz.swift
swift simge.swift "$GECICI/simge.iconset"
iconutil -c icns -o "$APP/Contents/Resources/simge.icns" "$GECICI/simge.iconset"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Kitapcik</string>
<key>CFBundleIdentifier</key><string>local.kitapcik</string>
<key>CFBundleName</key><string>Kitapçık</string>
<key>CFBundleDisplayName</key><string>Kitapçık</string>
<key>CFBundleIconFile</key><string>simge</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>tr</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Markdown</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string><string>public.plain-text</string></array>
</dict></array>
</dict></plist>
P
codesign --force --sign - "$APP"
# Açık olan sürüm bozulmasın diye paket tek seferde değiştirilir.
[ -e "$HEDEF" ] && mv "$HEDEF" "$GECICI/eski.app"
mv "$APP" "$HEDEF"
echo "Hazır: Kitapçık.app"
