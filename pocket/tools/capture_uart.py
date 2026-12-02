"""Receive a complete 240x160 BGR555 frame from the UART capture bitstream."""
import argparse
import sys
import fcntl
import os
from pathlib import Path
import select
import struct
import termios
import time
import tty
import zlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("port")
parser.add_argument("png", type=Path)
parser.add_argument("--keys", default="", help="tap these remote keys before reading (e.g. MA)")
parser.add_argument("--baud", type=int, choices=[115200,1000000], default=115200)
args = parser.parse_args()
fd = os.open(args.port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
old = termios.tcgetattr(fd)
buf = bytearray()
rows = []
try:
    tty.setraw(fd)
    cfg = termios.tcgetattr(fd)
    speed = getattr(termios, f"B{args.baud}", termios.B115200)
    cfg[4:6] = [speed, speed]
    termios.tcsetattr(fd, termios.TCSANOW, cfg)
    if sys.platform == "darwin" and args.baud == 1000000:
        fcntl.ioctl(fd, 0x80045402, struct.pack("I", args.baud))
    for key in args.keys.upper():
        os.write(fd, key.encode())
        time.sleep(0.06)
        os.write(fd, key.lower().encode())
        time.sleep(0.06)
    termios.tcflush(fd, termios.TCIFLUSH)
    os.write(fd,b"V")
    end = time.monotonic() + 40
    while len(rows) < 160:
        if time.monotonic() >= end:
            raise SystemExit(f"Timeout waiting for ordered scanlines, got {len(rows)}")
        if not select.select([fd], [], [], 1)[0]:
            continue
        try:
            buf.extend(os.read(fd, 4096))
        except BlockingIOError:
            continue
        while len(buf) >= 5:
            start = buf.find(b"GBA1")
            if start == -1:
                del buf[:-3]
                break
            del buf[:start]
            if len(buf)<5:
                break
            row = buf[4]
            line = bytearray()
            i = 5
            while i+3 <= len(buf) and len(line)<480:
                count = buf[i]
                if count == 0 or len(line)+count*2 > 480:
                    break
                line.extend(buf[i+1:i+3]*count)
                i += 3
            if len(line)!=480:
                if i+3>len(buf): break
                del buf[:1]
                continue
            if row == 0: rows.clear()
            if row == len(rows): rows.append(bytes(line))
            else: rows.clear()
            del buf[:i]
finally:
    termios.tcsetattr(fd, termios.TCSANOW, old)
    os.close(fd)

def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

rgb = bytearray()
colors = set()
for row in rows:
    rgb.append(0)
    for (pixel,) in struct.iter_unpack("<H", row):
        colors.add(pixel)
        for shift in (0, 5, 10):
            value = (pixel >> shift) & 31
            rgb.append(value << 3 | value >> 2)
header = struct.pack(">IIBBBBB", 240, 160, 8, 2, 0, 0, 0)
args.png.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                     chunk(b"IDAT", zlib.compress(rgb)) + chunk(b"IEND", b""))
print(f"{args.png}: 160 ordered rows, {len(colors)} colors")
