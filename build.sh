#!/bin/bash
# Builds dist/Foliwren.app. Usage: ./build.sh [--test] [--open] [--install] [--dmg]
# --dmg makes a copy to share: Apple silicon and Intel, signed ad hoc so no personal certificate is included.
set -euo pipefail; cd "$(dirname "$0")"
DMG=; [[ " $* " == *" --dmg "* ]] && DMG=1
ARCHS=$(uname -m); [ -z "$DMG" ] || ARCHS="arm64 x86_64"
BINS=(); for A in $ARCHS; do  # one folder each, or the second build overwrites the first
  B=(swift build -c release --triple "$A-apple-macosx14.0" --scratch-path ".build/$A"); "${B[@]}"; BINS+=("$("${B[@]}" --show-bin-path)/Foliwren"); done
mkdir -p dist; BIN=dist/Foliwren.bin; cp "${BINS[0]}" "$BIN"  # vtool corrupts a universal file with only one architecture
[ -z "$DMG" ] || lipo -create "${BINS[@]}" -output "$BIN"; strip -Sx "$BIN"
APP=dist/Foliwren.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# macOS draws Liquid Glass only for apps stamped with a current SDK; SwiftPM stamps the deployment target.
xcrun vtool -set-build-version macos 14.0 "$(plutil -extract Version raw "$(ls -d "$(xcode-select -p)"/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk)/SDKSettings.plist")" -replace -output "$APP/Contents/MacOS/Foliwren" "$BIN"; cp Info.plist "$APP/Contents/"
if [ ! -f dist/AppIcon.icns ] || [ site/icon.svg -nt dist/AppIcon.icns ]; then
  swift tools/icon.swift dist/AppIcon.iconset && iconutil -c icns dist/AppIcon.iconset -o dist/AppIcon.icns; fi
cp dist/AppIcon.icns "$APP/Contents/Resources/"
# Quick Look: a small sandboxed extension, built straight from its one source file.
QL="$APP/Contents/PlugIns/FoliwrenQuickLook.appex/Contents"; mkdir -p "$QL/MacOS"; cp QuickLook/Info.plist "$QL/"
QLS=(); for A in $ARCHS; do
  xcrun swiftc -O -parse-as-library -application-extension -target "$A-apple-macos14.0" -module-name FoliwrenQuickLook QuickLook/Preview.swift \
    -framework QuickLookUI -Xlinker -e -Xlinker _NSExtensionMain -o "dist/ql-$A"; QLS+=("dist/ql-$A"); done
lipo -create "${QLS[@]}" -output "$QL/MacOS/FoliwrenQuickLook"; strip -Sx "$QL/MacOS/FoliwrenQuickLook"; rm "${QLS[@]}"
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}'); [ -z "$DMG" ] || ID=
xattr -cr "$APP"; codesign --force --sign "${ID:--}" --entitlements QuickLook/sandbox.entitlements "${QL%/Contents}"; codesign --force --sign "${ID:--}" "$APP"
for A in $ARCHS; do lipo "$APP/Contents/MacOS/Foliwren" -verify_arch "$A"; done
[[ " $* " == *" --test "* ]] && "$APP/Contents/MacOS/Foliwren" --selftest
if [ -n "$DMG" ]; then
  T=$(mktemp -d); cp -R "$APP" "$T/"; ln -s /Applications "$T/Applications"
  hdiutil create -quiet -ov -volname Foliwren -srcfolder "$T" -format ULFO dist/Foliwren.dmg; rm -rf "$T"; echo "Built dist/Foliwren.dmg"; fi
[[ " $* " == *" --install "* ]] && mkdir -p ~/Applications && rm -rf ~/Applications/Foliwren.app && cp -R "$APP" ~/Applications/ && APP=~/Applications/Foliwren.app
[[ " $* " == *" --open "* ]] && open "$APP"
echo "Built $APP"
