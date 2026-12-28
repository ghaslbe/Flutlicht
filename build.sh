#!/bin/zsh
# Baut build/Flutlicht.app. Mit "./build.sh run" wird die App danach gestartet.
# UNIVERSAL=1 baut für Apple-Chips und Intel zugleich.
set -e
cd "$(dirname "$0")"
ARCHS=(); [[ -n "$UNIVERSAL" ]] && ARCHS=(--arch arm64 --arch x86_64)
swift build -c release --product Flutlicht $ARCHS
BIN=$(swift build -c release $ARCHS --show-bin-path)
APP=build/Flutlicht.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources/audio $APP/Contents/Resources/bilder
rsync -a --delete --exclude '.*' Assets/audio/ $APP/Contents/Resources/audio/
rsync -a --delete --exclude '.*' Assets/bilder/ $APP/Contents/Resources/bilder/
rm -f $APP/Contents/MacOS/Flutlicht
cp "$BIN/Flutlicht" $APP/Contents/MacOS/Flutlicht
cat > $APP/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Flutlicht</string>
<key>CFBundleIdentifier</key><string>local.flutlicht.game</string>
<key>CFBundleName</key><string>Flutlicht</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.sports-games</string>
<key>GCSupportsControllerUserInteraction</key><true/>
<key>GCSupportedGameControllers</key><array><dict><key>ProfileName</key><string>ExtendedGamepad</string></dict></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - $APP
echo "Fertig: $APP"
[[ "$1" == "run" ]] && open $APP || true
