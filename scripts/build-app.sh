#!/bin/bash
# Builds Halo.app into ./build (Apple Silicon and Intel, macOS 13 and later) and optionally launches it (pass --run).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Halo"

# The Now Playing reader that /usr/bin/perl loads (see Helpers/NowPlaying).
mkdir -p .build/helpers
clang -fobjc-arc -O2 -Wall -dynamiclib -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -framework Foundation -o .build/helpers/libHaloNowPlaying.dylib Helpers/NowPlaying/HaloNowPlaying.m

APP=build/Halo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Halo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/helpers/libHaloNowPlaying.dylib "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/Resources/libHaloNowPlaying.dylib" >/dev/null 2>&1
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $PWD/$APP"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x Halo 2>/dev/null || true
  sleep 0.3
  open "$APP"
fi
