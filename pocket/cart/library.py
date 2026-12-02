"""Pack the three built-in cartridges into 512-byte banks."""
from pathlib import Path
import struct

root = Path(__file__).resolve().parents[1]
demo = (root / "cart/demo.hex").read_text().split()
banks = [[int(word, 16) for word in demo]]
for name in ("shades", "stripes"):
    data = (root / f"roms/tests/{name}.gba").read_bytes()
    banks.append([word for word, in struct.iter_unpack("<I", data)])
words = []
for bank in banks:
    if len(bank) > 128:
        raise ValueError("Cartridge exceeds its 512-byte bank")
    words.extend(bank + [0] * (128 - len(bank)))
(root / "cart/library.hex").write_text("".join(f"{word:08x}\n" for word in words))
