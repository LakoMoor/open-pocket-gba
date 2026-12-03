.syntax unified
.cpu arm7tdmi
.arm
.global _start
_start:
    ldr r0, =0x04000000
    @ Play a short PSG pulse so the USB audio path can be checked on the board.
    mov r1, #0x80
    strb r1, [r0, #0x84]    @ Master enable
    ldr r1, =0x2277
    strh r1, [r0, #0x80]    @ Pulse 2 to both outputs
    ldr r1, =0xc280
    strh r1, [r0, #0x68]    @ Half duty, falling envelope
    ldr r1, =0xc6d6
    strh r1, [r0, #0x6c]    @ Trigger with length enabled (440 Hz)
    mov r1, #0x0100
    strh r1, [r0]           @ Mode 0, BG0 enabled
    mov r1, #0x1e00
    strh r1, [r0, #8]       @ Tiles at 0, screen block 30
    ldr r2, =0x05000000
    ldr r1, =0x03ff7c00
    str r1, [r2]            @ Blue backdrop and yellow tile pixels
    ldr r2, =0x06000000
    ldr r1, =0x11111111
    mov r3, #8
tile:
    str r1, [r2], #4
    subs r3, r3, #1
    bne tile
    mov r1, #0
    mov r3, #8
blank:
    str r1, [r2], #4
    subs r3, r3, #1
    bne blank
    ldr r2, =0x0600f000
    mov r4, #0
row:
    mov r3, #0
column:
    eor r1, r3, r4
    and r1, r1, #1
    strh r1, [r2], #2
    add r3, r3, #1
    cmp r3, #32
    bne column
    add r4, r4, #1
    cmp r4, #32
    bne row
    ldr r2, =0x04fff000     @ Board diagnostic register
    ldr r1, =0x47424121
    str r1, [r2]
done:
    b done
