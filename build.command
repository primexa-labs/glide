#!/bin/zsh
# Glide 3.7. Run from the unpacked source folder with Xcode Command Line Tools.
set -eu
cd "${0:A:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/GlideBuild.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Glide.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources"
cp -X Glide.icns "$out/Resources/Glide.icns"
cat > "$out/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>Glide.icns</string>
<key>CFBundleExecutable</key><string>Glide</string>
<key>CFBundleName</key><string>Glide</string>
<key>CFBundleIdentifier</key><string>tech.primexa.glide</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleShortVersionString</key><string>3.7</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSAppleEventsUsageDescription</key><string>Glide controls volume, play/pause and playback position in Spotify or Music when you tap or slide on the trackpad.</string>
<key>NSAudioCaptureUsageDescription</key><string>Glide adjusts the selected app’s audio locally. No audio is saved or sent anywhere.</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
bin="$out/MacOS/Glide"
xcrun --sdk macosx clang -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -Os -Wl,-dead_strip -Werror=unguarded-availability -Werror=unguarded-availability-new \
  -fobjc-arc -framework ServiceManagement -framework Cocoa -framework ApplicationServices \
  -framework IOKit -framework CoreAudio Glide.m -o "$bin"
xcrun lipo "$bin" -verify_arch arm64 x86_64
plutil -lint "$out/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
if [[ -e Glide.app || -L Glide.app ]]; then
  if [[ -L Glide.app || "$(plutil -extract CFBundleIdentifier raw Glide.app/Contents/Info.plist)" != tech.primexa.glide ]]; then
    echo 'Refusing to replace an unrelated app.' >&2
    exit 1
  fi
  mv Glide.app "$stage/previous.app"
fi
if ! cp -RX "$app" ./Glide.app; then
  [[ ! -d "$stage/previous.app" ]] || mv "$stage/previous.app" ./Glide-previous.app
  exit 1
fi
codesign --verify --all-architectures Glide.app
echo "Built Glide 3.7 in $PWD/Glide.app"
