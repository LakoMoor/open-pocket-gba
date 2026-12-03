#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
iverilog -g2012 -s sound_tb -o build/av-sound vendor/open-pocket-gbc/gbc_snd.v rtl/gba_psg.sv sim/sound_tb.sv
vvp build/av-sound
iverilog -g2012 -s stream_tb -o build/av-stream rtl/studio_stream.sv sim/stream_tb.sv
vvp build/av-stream
