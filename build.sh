#!/bin/bash
# Builds dist/FreeGlyph.dmg. Needs only the Xcode Command Line Tools.
# The app checks UPDATE_REPO's GitHub releases for newer versions. In a fork, run UPDATE_REPO=you/your-fork ./build.sh
set -euo pipefail
cd "$(dirname "$0")"
OUT=dist/build APP=dist/build/dmg/FreeGlyph.app V=vendor/mediaremote-adapter
rm -rf "$OUT" && mkdir -p "$APP"/Contents/{MacOS,Resources,Frameworks} "$OUT/AppIcon.iconset"
FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$FW/Versions/A/Resources"

pids=()
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos14.0 Sources/*.swift -o "$OUT/app-$arch" & pids+=($!)
done
clang -dynamiclib -fobjc-arc -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -I$V/include -I$V/src \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  $V/src/{adapter,private,utility}/*.m -o "$FW/Versions/A/MediaRemoteAdapter" & pids+=($!)
for pid in "${pids[@]}"; do wait "$pid"; done

lipo -create "$OUT"/app-* -output "$APP/Contents/MacOS/FreeGlyph"
for s in 16 32 128 256 512; do
  sips -z $s $s icon.png --out "$OUT/AppIcon.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) icon.png --out "$OUT/AppIcon.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$OUT/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp Info.plist "$APP/Contents/"
plutil -insert FreeGlyphUpdateRepo -string "${UPDATE_REPO-abh1nav9/freeglyph}" "$APP/Contents/Info.plist"
cp $V/bin/mediaremote-adapter.pl "$APP/Contents/Resources/"
cp $V/LICENSE "$APP/Contents/Resources/mediaremote-adapter-LICENSE.txt"

ln -s A "$FW/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FW/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FW/Resources"
plutil -create xml1 "$FW/Resources/Info.plist"
plutil -insert CFBundleIdentifier -string com.vandenbe.MediaRemoteAdapter "$FW/Resources/Info.plist"
plutil -insert CFBundleExecutable -string MediaRemoteAdapter "$FW/Resources/Info.plist"
plutil -insert CFBundlePackageType -string FMWK "$FW/Resources/Info.plist"

# shortcut: ad-hoc signature, so other Macs need "Open Anyway"; use a Developer ID and notarize to remove that.
codesign --force --sign - "$FW"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/FreeGlyph" --self-test

ln -s /Applications "$OUT/dmg/Applications"
cp "Read me first.txt" "$OUT/dmg/"
hdiutil create -quiet -ov -volname FreeGlyph -srcfolder "$OUT/dmg" -format UDZO dist/FreeGlyph.dmg
echo "Built dist/FreeGlyph.dmg"
