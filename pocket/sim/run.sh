#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
verilator --binary --timing -Wno-fatal --top-module boot_tb --Mdir build/sim \
    vendor/gbatang/*.v rtl/bios_rom.v rtl/gba_boot.sv sim/boot_tb.sv
exec build/sim/Vboot_tb
