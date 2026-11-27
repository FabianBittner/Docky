#!/usr/bin/env bash
# Baut build/Docky.app (Release, ad-hoc signiert).
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="0.1.0"
BUILD_NUMBER="1"
APP="build/Docky.app"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Docky" "$APP/Contents/MacOS/Docky"
cp -R "$BIN_DIR/Docky_Docky.bundle" "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Docky</string>
    <key>CFBundleIdentifier</key>
    <string>local.docky.Docky</string>
    <key>CFBundleName</key>
    <string>Docky</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>de</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>de</string>
        <string>en</string>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Docky zeigt den Inhalt von Ordnern, die du ins Dock legst.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>Docky zeigt den Inhalt von Ordnern, die du ins Dock legst.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>Docky zeigt den Inhalt von Ordnern, die du ins Dock legst.</string>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>Docky zeigt den Inhalt von Ordnern, die du ins Dock legst.</string>
    <key>NSNetworkVolumesUsageDescription</key>
    <string>Docky zeigt den Inhalt von Ordnern, die du ins Dock legst.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Docky zeigt deine nächsten Termine im Kalender-Widget.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Docky meldet in der Notch, wenn sich Bluetooth-Geräte verbinden oder trennen.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Docky misst die Lautstärke des Systemtons für den Leuchtrand. Nichts wird gespeichert.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Docky steuert Spotify und Apple Music und schaltet auf Wunsch den Dunkelmodus um.</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Dieselben Begründungen je Sprache.
for LANGUAGE in de en; do
    if [ "$LANGUAGE" = de ]; then
        REASON="Docky zeigt den Inhalt von Ordnern, die du ins Dock legst."
        MUSIC="Docky steuert Spotify und Apple Music und schaltet auf Wunsch den Dunkelmodus um."
        CALENDAR="Docky zeigt deine nächsten Termine im Kalender-Widget."
        BLUETOOTH="Docky meldet in der Notch, wenn sich Bluetooth-Geräte verbinden oder trennen."
        AUDIO="Docky misst die Lautstärke des Systemtons für den Leuchtrand. Nichts wird gespeichert."
    else
        REASON="Docky shows the contents of folders you add to the dock."
        MUSIC="Docky controls Spotify and Apple Music and toggles dark mode on request."
        CALENDAR="Docky shows your upcoming events in the calendar widget."
        BLUETOOTH="Docky shows in the notch when Bluetooth devices connect or disconnect."
        AUDIO="Docky measures the system audio level for the edge glow. Nothing is stored."
    fi
    mkdir -p "$APP/Contents/Resources/$LANGUAGE.lproj"
    for KEY in NSDesktopFolderUsageDescription NSDocumentsFolderUsageDescription NSDownloadsFolderUsageDescription NSRemovableVolumesUsageDescription NSNetworkVolumesUsageDescription; do
        printf '"%s" = "%s";\n' "$KEY" "$REASON"
    done > "$APP/Contents/Resources/$LANGUAGE.lproj/InfoPlist.strings"
    printf '"NSCalendarsFullAccessUsageDescription" = "%s";\n' "$CALENDAR" \
        >> "$APP/Contents/Resources/$LANGUAGE.lproj/InfoPlist.strings"
    printf '"NSBluetoothAlwaysUsageDescription" = "%s";\n' "$BLUETOOTH" \
        >> "$APP/Contents/Resources/$LANGUAGE.lproj/InfoPlist.strings"
    printf '"NSAudioCaptureUsageDescription" = "%s";\n' "$AUDIO" \
        >> "$APP/Contents/Resources/$LANGUAGE.lproj/InfoPlist.strings"
    printf '"NSAppleEventsUsageDescription" = "%s";\n' "$MUSIC" \
        >> "$APP/Contents/Resources/$LANGUAGE.lproj/InfoPlist.strings"
done

codesign --force --sign - "$APP"
echo "Fertig: $APP"
