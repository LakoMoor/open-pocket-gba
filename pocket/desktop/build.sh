#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Open Pocket GBA Studio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp desktop/Studio.swift build/main.swift
swiftc -target "$(uname -m)-apple-macos12.0" -O -framework AppKit -framework AVFoundation build/main.swift desktop/StreamAudio.swift desktop/Programmer.swift -o "$app/Contents/MacOS/Studio"
cp desktop/Info.plist "$app/Contents/Info.plist"
# Modern ICNS accepts a PNG representation in its 512-point chunk.
python3 - "$app/Contents/Resources/Pocket.icns" <<'PYICON'
from pathlib import Path
import struct
import sys
png = Path("web/icon512.png").read_bytes()
Path(sys.argv[1]).write_bytes(struct.pack(">4sI4sI", b"icns", 16 + len(png), b"ic09", 8 + len(png)) + png)
PYICON
python3 desktop/bundle-loader.py "$app/Contents/Resources"
firmware="$app/Contents/Resources/open-pocket-gba.fs"
if [[ -n ${STUDIO_RELEASE_BITSTREAM:-} ]]; then
    cp "$STUDIO_RELEASE_BITSTREAM" "$firmware"
    printf '%s' "${STUDIO_BIOS_LABEL:-Открытый BIOS Normmatt}" > "$app/Contents/Resources/firmware-bios.txt"
elif [[ -f "$firmware" ]]; then
    unlink "$firmware"
fi
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/Open-Pocket-GBA-Studio-macOS.zip
