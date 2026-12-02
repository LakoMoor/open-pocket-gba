"""Generate sparse FAT16 and partitioned FAT32 fixtures using the demo ROM."""
from pathlib import Path
import struct
import sys

fat32 = sys.argv[1:] == ["fat32"]
sectors = bytearray(7 * 512)
def word(offset, value):
    struct.pack_into("<H", sectors, offset, value)
def dword(offset, value):
    struct.pack_into("<I", sectors, offset, value)
# Stored sectors: boot, FAT, root, unused, file head, file tail, MBR.
sectors[0] = 0xeb
word(11, 512)
sectors[13] = sectors[16] = 1
word(14, 1)
word(510, 0xaa55)
if fat32:
    dword(32, 80000)
    dword(36, 640)
    dword(44, 2)
    sectors[82:90] = b"FAT32   "
    dword(512 + 4*2, 0x0ffffff8)
    dword(512 + 4*3, 5)
    dword(512 + 4*5, 0x0fffffff)
    sectors[3072+450] = 0x0c
    dword(3072+454, 2048)
    dword(3072+458, 80000)
    word(3072+510, 0xaa55)
else:
    word(17, 16)
    word(19, 8192)
    word(22, 32)
    word(512+2*3, 5)
    word(512+2*5, 0xffff)
# Distinct bytes across the cluster boundary catch repeated sectors and padding.
demo = b"".join(struct.pack("<I", int(w, 16)) for w in Path("cart/demo.hex").read_text().split())
rom = demo + bytes((i % 251 for i in range(777-len(demo))))
entries = [(b"\xe5ELETED GBA",32,2),(b"FOLDER  GBA",16,2),
           (b"SHADES  GBA",32,2),(b"CHECKER GBA",32,3)]
for i, (name, attr, cluster) in enumerate(entries):
    pos = 1024 + i * 32
    sectors[pos:pos+11] = name
    sectors[pos+11] = attr
    word(pos+26, cluster)
    dword(pos+28, len(rom))
sectors[2048:2048+len(rom)] = rom
Path("build/sd-card.hex").write_text("".join(f"{n:04x}\n" for n, in struct.iter_unpack("<H", sectors)))
Path("build/sd-demo.hex").write_text("".join(f"{b:02x}\n" for b in rom))
