"""Measure legacy or Studio transfers and record unsigned PCM from a real board."""
import argparse
import collections
import fcntl
import json
import os
import select
import struct
import termios
import time
import tty
import wave

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("port")
parser.add_argument("--mode", choices=["legacy","compatible","turbo"], default="compatible")
parser.add_argument("--seconds", type=float, default=8)
parser.add_argument("--wav")
parser.add_argument("--tap", help="tap one menu key after two seconds")
args = parser.parse_args()
fd = os.open(args.port, os.O_RDWR | os.O_NONBLOCK | os.O_NOCTTY)
old = termios.tcgetattr(fd)
buf = bytearray()
audio = bytearray()
rows = set()
pictures = []
frame_times = []
row_count = wire_bytes = 0
pixels = bytearray(240 * 160 * 2)
try:
    tty.setraw(fd)
    config = termios.tcgetattr(fd)
    config[4:6] = [termios.B115200]*2
    termios.tcsetattr(fd,termios.TCSANOW,config)
    termios.tcflush(fd,termios.TCIFLUSH)
    if args.mode=="turbo":
        os.write(fd,b"W")
        termios.tcdrain(fd)
        time.sleep(.15)
        fcntl.ioctl(fd,0x80045402,struct.pack("I",1500000))
    os.write(fd,b"V" if args.mode=="legacy" else b"J")
    start=last=time.monotonic()
    tapped=released=False
    def frame():
        if len(rows)==160:
            frame_times.append(time.monotonic()-start)
            pictures.append(hash(bytes(pixels)))
    while time.monotonic()-start<args.seconds:
        now=time.monotonic()
        if now-last>.5:
            os.write(fd,b"~");last=now
        if args.tap and now-start>2 and not tapped:
            os.write(fd,args.tap.upper().encode());tapped=True
        if tapped and not released and now-start>2.12:
            os.write(fd,args.tap.lower().encode());released=True
        if not select.select([fd],[],[],.05)[0]:continue
        try: chunk=os.read(fd,65536)
        except BlockingIOError:continue
        wire_bytes+=len(chunk);buf.extend(chunk)
        pos=0
        while len(buf)-pos>=4:
            header=buf[pos:pos+4]
            if header==b"GBF1":
                frame();pos+=4;continue
            if len(buf)-pos<5:break
            if header==b"GBS1" and buf[pos+4]==32:
                if len(buf)-pos<37:break
                audio.extend(buf[pos+5:pos+37]);pos+=37;continue
            if header!=b"GBA1" or buf[pos+4]>=160:pos+=1;continue
            y=buf[pos+4];x=0;end=pos+5
            while x<240 and end+3<=len(buf):
                n=buf[end]
                if not n or x+n>240:x=241;break
                x+=n;end+=3
            if x>240:pos+=1;continue
            if x<240:break
            row=b"".join(bytes(buf[j+1:j+3])*buf[j] for j in range(pos+5,end,3))
            pixels[y*480:(y+1)*480]=row
            rows.add(y);row_count+=1;pos=end
            if args.mode=="legacy" and y==159:
                frame();os.write(fd,b"V")
        del buf[:pos]
finally:
    os.write(fd,b"0!");termios.tcdrain(fd);termios.tcsetattr(fd,termios.TCSANOW,old);os.close(fd)
if args.wav and audio:
    with wave.open(args.wav,"wb") as w:
        w.setparams((1,1,16000 if args.mode=="turbo" else 4000,0,"NONE",""))
        w.writeframes(audio)
print(json.dumps(dict(mode=args.mode,frames=len(frame_times),first_s=frame_times[:1],fps=(len(frame_times)-1)/(frame_times[-1]-frame_times[0]) if len(frame_times)>1 else 0,
    distinct_pictures=len(set(pictures)), rows=row_count,wire_bytes=wire_bytes,audio_bytes=len(audio),levels=collections.Counter(audio).most_common(8))))
if not frame_times:raise SystemExit(1)
