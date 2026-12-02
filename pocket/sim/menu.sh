#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
verilator --binary --timing -Wno-fatal --top-module menu_tb --Mdir build/menu-test \
    rtl/pocket_menu.sv rtl/uart_frame.sv rtl/uart_pad.sv sim/menu_tb.sv
exec build/menu-test/Vmenu_tb
