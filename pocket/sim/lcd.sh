#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
verilator --binary --timing -Wno-fatal --top-module lcd_tb --Mdir build/lcd-test rtl/pocket_lcd.sv sim/lcd_tb.sv
exec build/lcd-test/Vlcd_tb
