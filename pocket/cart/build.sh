#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
clang -target armv4t-none-eabi -c cart/demo.s -o build/demo.o
llvm-objcopy -O binary -j .text build/demo.o build/demo.bin
python3 - <<'PY'
from pathlib import Path
import struct

code = Path("build/demo.bin").read_bytes()
if not 0 < len(code) <= 256:
    raise SystemExit("The diagnostic cartridge has a 256-byte ROM window")
words = struct.iter_unpack("<I", code)
Path("cart/demo.hex").write_text("".join(f"{word:08x}\n" for (word,) in words))
PY
python3 cart/library.py
