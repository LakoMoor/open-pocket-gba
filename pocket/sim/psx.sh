#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
iverilog -g2012 -s psx_tb -o build/psx-test rtl/psx_pad.sv rtl/pocket_menu.sv sim/psx_tb.sv
vvp build/psx-test
