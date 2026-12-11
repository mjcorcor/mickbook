#!/bin/bash
# Builds MickPix.app and MickPix.dmg. Needs macOS 14+ and Apple's Command Line Tools
# (install them once with: xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are missing. Run: xcode-select --install   then run this script again."
  exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"
OUT="build"
APP="$OUT/MickPix.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for ARCH in arm64 x86_64; do
  echo "Compiling for ${ARCH}..."
  xcrun swiftc -O -parse-as-library -swift-version 5 \
    -sdk "$SDK" -target "$ARCH-apple-macos14.0" \
    Sources/MickPix/*.swift -o "$OUT/MickPix-$ARCH"
done
lipo -create "$OUT/MickPix-arm64" "$OUT/MickPix-x86_64" -output "$APP/Contents/MacOS/MickPix"
rm "$OUT"/MickPix-arm64 "$OUT"/MickPix-x86_64

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signature (free; no Apple developer account needed).
codesign --force --deep --sign - "$APP"

echo "Making the disk image..."
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MickPix" -srcfolder "$STAGE" -ov -format UDZO "$OUT/MickPix.dmg" >/dev/null
rm -rf "$STAGE"

echo
echo "Done: $(pwd)/$OUT/MickPix.dmg"
echo "Open it and drag MickPix into Applications."
