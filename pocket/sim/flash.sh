#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
verilator --binary --timing -Wno-fatal --top-module flash_cart_tb --Mdir build/flash-test \
    rtl/flash_cart.sv vendor/open-pocket-gbc/spi_byte.sv sim/flash_cart_tb.sv
build/flash-test/Vflash_cart_tb
