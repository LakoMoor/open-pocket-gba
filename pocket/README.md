# Open Pocket GBA · USB Studio

This Tang Nano 20K target boots the Normmatt BIOS on GBATang's ARM/Thumb CPU. The board draws a Pocket-style menu on HDMI. USB Studio reads the board's 240×160 display and sends keypad events over the same USB-C cable.

![Pocket menu captured over the board UART](img/pocket-menu-fpga.png)

Hardware verification: loaded the release bitstream into SRAM, opened Library from the PC, selected Shades, waited for BIOS startup and returned to the menu over USB. Each capture contained all 160 ordered rows. [Library capture](img/pocket-library-fpga.png) · [Shades capture](img/shades-fpga.png).

## Start

From the repository root, with OSS CAD Suite tools on PATH:

```sh
./build.sh gba_pocket
openFPGALoader -b tangnano20k -m pocket/build/gba-nano20k.fs
python3 -m http.server 18765 --bind 127.0.0.1 --directory pocket/web
```

Open [USB Studio](http://127.0.0.1:18765) in desktop Chrome or Edge, click **Подключить USB** and select the serial interface of the board (normally the second FT2232 channel). A serial monitor must release the port before Studio connects. SRAM loading lasts until the next power cycle.

After power-on or S2 reset, the CPU starts the BIOS with no cartridge selected. Open the Pocket menu with S1, M, Triangle, or Select + Start, then select a cartridge in Library. F2 and Restart run the BIOS again with the current cartridge selection. With an absent cartridge the GBA bus returns its halfword-address open-bus pattern. The personal BIOS boot display is limited by the current PPU implementation. The Library has three embedded cartridges: Checkerboard, Shades and Stripes. A launches the selected entry through BIOS reset. Display selects Sharp or Scanlines; Controls and Info give on-board help. Menu navigation pauses the CPU. S1 or M toggles the menu, B backs out, Enter resumes, F2 restarts the cartridge. S2 resets the whole target to the home menu.

| PC input | GBA |
|---|---|
| Arrows | D-pad |
| X / Z | A / B |
| Q / E | L / R |
| Enter / Left Shift | Start / Select |
| M / F2 | Menu / restart |

USB Studio also provides pointer controls and PNG capture. A request byte `V` starts a progressive scan of the live picture at 115200 baud. Each row begins with `GBA1` and an 8-bit row number. Runs consist of an unsigned count and one little-endian BGR555 pixel. Runs sum to 240 pixels per row. The refresh rate depends on the number of color changes; motion may span multiple game frames. Short PPU read slots are shared with HDMI. Input uses the Open Pocket GBC ASCII press/release protocol plus Q/E for the shoulder buttons.

On macOS or Linux capture directly from the serial port, e.g.:

```sh
python3 pocket/tools/capture_uart.py /dev/cu.usbserial-20230306211 menu.png
```

Set TOOLS to the OSS CAD Suite directory when its binaries are outside PATH. Run the core regression with `pocket/sim/run.sh` and the UART/menu regression with `pocket/sim/menu.sh`. Regenerate the library from the included binaries with `python3 pocket/cart/library.py`.

This configuration implements a compact BG0 tile renderer, IWRAM and KEYINPUT. The library includes three built-in ROM banks and an external SDRAM cartridge. Display settings are volatile. Save states, Direct Sound FIFO/DMA, sprite and bitmap modes require further core work. OpenLara requires further GBA hardware support.

Local builds can set `STUDIO_BIOS_LABEL` when packaging a personal bitstream. Studio displays that label before installing the firmware. The locally preserved personal BIOS and derived bitstreams are kept under `build/private-bios`.

## Store a game from Studio

In the native Mac app select the board and click **Загрузить игру…**. Choose an uncompressed `.gba` up to **6 MiB minus 16 bytes**. After confirmation Studio writes one saved cartridge into the board's Winbond W25Q64 Flash and installs the included public firmware. This replaces the previous saved ROM and the startup FPGA image. Both writes use verification. The game remains after unplugging USB and is copied into SDRAM on startup.

Flash layout is FPGA configuration at offset 0, reserved space below 2 MiB, and the saved ROM at `0x200000` through the end of the 8 MiB chip. The 16-byte `GBAR` header contains little-endian length, CRC32 and format version 1. The FPGA checks bounds and CRC before launching. An empty or damaged slot leaves the BIOS running without a cartridge. This stores the ROM; game save RAM is still outside the compact GBA target. CPU and video compatibility limits still apply.

## Program the board from macOS Studio

Select the USB serial channel for the target board, then **Прошить плату…**. Choose the included release bitstream (open Normmatt BIOS) or browse for a Tang Nano 20K `.fs` file. **Загрузить в SRAM** replaces the running design until power is removed. **Записать во Flash…** replaces the startup design after a second confirmation and requests verification. Keep the USB cable attached until the log reports completion. Studio uses the serial number of the selected Sipeed bridge, releases the UART for programming, and reconnects a previously active session. The release includes openFPGALoader, libftdi and libusb. The browser Studio uses Web Serial for playback and controls; board programming is available in the native Mac app.

To build the Mac app, install openFPGALoader and Xcode command line tools. Set `STUDIO_RELEASE_BITSTREAM` to the public bitstream to include it in the app. A build without this setting uses the file picker.

![Native Studio with a live FPGA picture](img/studio4-mac.png)

## Live picture and audio

Studio 0.4 retains the previous frame and updates changed 240-pixel rows. It displays the rate of complete FPGA scans. A still frame can complete with a four-byte marker, while a scrolling picture or a full refresh takes more bandwidth. The FPGA periodically refreshes the entire image. On the physical board the menu measured 58.2 scans/s at 1.5 Mbaud, with the first full picture after 89 ms. The previous full-frame protocol measured 1.7 frames/s on the same menu. These measurements describe a mostly static image; motion and frequent full redraws consume more bandwidth. Native Studio probes 1.5 Mbaud, with a timed fallback to 115200 baud. In web Studio choose the USB speed before connecting. Both clients support legacy full-frame firmware.

The GBA memory bus drives the four-channel Game Boy PSG from Open Pocket GBC (two pulse channels, wave and noise). A byte-lane adapter translates GBA register writes. The FPGA mixes mono unsigned PCM and inserts 32-sample packets between rows. Turbo mode samples at approximately 16 kHz, and compatible mode samples at 4 kHz. Menu button clicks also come from the FPGA. The current GBA target supports PSG register writes; Direct Sound sample FIFOs, DMA playback, and GBA-specific wave bank switching are still outside this target. Audio plays through the computer.

At the default UART rate `J` starts the compatible stream. For turbo, send `W` at 115200, change the host to 1500000 and send `J`. Each subsequent `J` requests a full refresh. `~` keeps the link alive; `!` or two seconds of silence releases the link. Packets are `GBA1` + row + RLE triples, `GBF1` (frame end) and `GBS1` + length 32 + 32 unsigned PCM samples. Run `pocket/sim/av.sh` for waveform and packet regressions, and `node sim/studio.mjs` from the pocket directory to check the web decoder.

## DualShock controller

Plug a wired PlayStation or PlayStation 2 pad into **port 1** of the Sipeed retro adapter. The connector uses the Open Pocket GBC wiring on Tang Nano 20K: CLK **17**, SEL/CS **18**, DAT/MISO **19**, CMD/MOSI **20** (FPGA package pins). Use the adapter's controller power and ground. The FPGA signals use 3.3 V logic.

The D-pad moves in games and menus. Circle is GBA **A** (confirm), Cross is **B** (back), and Start and Select map directly. L1 or L2 is GBA **L**, R1 or R2 is **R**. Triangle opens and closes the Pocket menu. UART controls can be used at the same time. Open **Controls** to see **Pad OK** after a valid digital or analog reply. Unplugging clears the controller buttons on the next poll. The GBA input uses the digital D-pad.

Run `pocket/sim/psx.sh` with Icarus Verilog to check the wire commands, button mapping, menu launch, and disconnect handling.

## Play from microSD

Use a FAT16 or FAT32 card with 512-byte sectors. Put the uncompressed `.gba` files in its root directory. Open **Library → Browse microSD**. The first row shows the selected file by its FAT short name. Use **Next file** or **Previous file** to browse, **Play** to copy it into SDRAM and boot, or **Rescan card** after inserting a card. Up to 256 root entries with a GBA extension can be browsed. Each ROM must fit the board’s 8 MiB SDRAM. Loading replaces the previous external cartridge. The card interface only reads. The loader does not expand CPU or video compatibility. Try the included `pocket/roms/tests/shades.gba` first.

On a physical 8 GB FAT32 card the board enumerated and booted both Shades and Stripes. The UART capture of Shades matched the built-in reference pixel for pixel. macOS metadata can also appear under a short alias starting with an underscore. Select the entry named after the ROM. [Shades on microSD](img/sd-shades-selected.png) · [Shades output](img/sd-shades-fpga.png) · [Stripes output](img/sd-stripes-fpga.png).

The socket pinout and SDRAM controller come from Open Pocket GBC. The one-bit native SD host and FAT partition walker are adapted from [FPGA-SDcard-Reader](https://github.com/WangXuan95/FPGA-SDcard-Reader/tree/71d6b36f4df548b71dba1aa32a7ea14846fb5175). The GBA integration selects files by directory index, supports 8.3 aliases, checks lengths, and arbitrates SDRAM between the loader and both ARM memory ports. Run `pocket/sim/sd.sh` with Icarus Verilog and Verilator for the card and external cartridge regressions.

## Sources

- [GBATang](https://github.com/nand2mario/gbatang/tree/a8f9d182053a8108a7859c35613794cae9b72319) supplies the CPU and open Normmatt BIOS. Vendor notices are included.
- [Open Pocket GBC](https://github.com/LakoMoor/open-pocket-gbc/tree/865574cf0c5d9c5dfb2b850a8019dd04cab8979f) supplies the font, UART receiver, HDMI and Gowin board support.
- [GBA Tests](https://github.com/jsmolka/gba-tests/tree/a7113b67e63f83a9b321696ddd7042ccfad6c881) supplies the MIT-licensed Shades and Stripes cartridges.

## Desktop and hosted Studio

[Launch USB Studio on GitHub Pages](https://lakomoor.github.io/open-pocket-gba/). In desktop Chrome or Edge, use the browser's Install app action for a standalone window. After the first online visit the installed web assets are available offline. The board remains connected to the client computer; capture and keypad traffic stay in the browser.

On macOS, the release includes a separate native AppKit application. Extract the ZIP, open **Open Pocket GBA Studio**, select the USB serial channel and click **Подключить**. It supports the same keyboard controls and PNG capture without a browser. The distributed binary targets Apple Silicon, macOS 12 or later, and is ad-hoc signed. Use `pocket/desktop/build.sh` to build for the current Mac. Automated capture uses the executable inside the app bundle with `--capture /dev/cu.usbserial-… screen.png`.

## ST7735S display

The 1.44-inch, 128×128, 4-wire SPI ST7735S from Open Pocket GBC uses the same wiring. Power the 3.3 V module and connect ground. Pins below are FPGA package pin numbers, as labelled in the original board constraints.

| Module signal | Nano 20K pin |
|---|---|
| SCL / SCK | 73 |
| SDA / MOSI | 74 |
| RES | 71 |
| DC | 72 |
| CS | 53 |
| BL control | 52 |

The LCD displays the same composed game/menu at 128×85 with black borders. The controller sends RGB565 over 13.5 MHz SPI, uses offsets (2, 3) and MADCTL 0xC8. It reads pixels during HDMI blanking and yields to USB capture. The panel needs no additional frame buffer. Run `pocket/sim/lcd.sh` to decode a full 16,384-pixel SPI frame and check scaling, color order and arbitration stalls. Physical panel appearance has not been independently observed.
