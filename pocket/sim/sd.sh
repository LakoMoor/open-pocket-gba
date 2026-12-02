#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
python3 sim/sd_image.py
iverilog -g2012 -s sd_tb -o build/sd-test vendor/sd-reader/*.v rtl/sd_library.sv sim/sd_fake.v sim/sd_tb.sv
vvp build/sd-test
python3 sim/sd_image.py fat32
vvp build/sd-test +fat32
verilator --binary --timing -Wno-fatal --top-module sd_boot_tb --Mdir build/sd-boot \
    vendor/gbatang/*.v rtl/bios_rom.v rtl/gba_boot.sv rtl/cart_bus.sv sim/sd_boot_tb.sv
build/sd-boot/Vsd_boot_tb
