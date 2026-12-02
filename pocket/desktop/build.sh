#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Open Pocket GBA Studio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -target "$(uname -m)-apple-macos12.0" -O -framework AppKit desktop/Studio.swift -o "$app/Contents/MacOS/Studio"
cp desktop/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/Open-Pocket-GBA-Studio-macOS.zip
