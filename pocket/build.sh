#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -n ${TOOLS:-} ]]; then export PATH="$TOOLS/bin:$PATH"; fi
mkdir -p build
yosys -Q -l build/synth.log -p '
  read_verilog vendor/open-pocket-gbc/gbc_snd.v rtl/bios_rom.v vendor/gbatang/gba_cpu*.v
  read_verilog vendor/open-pocket-gbc/pll_hdmi480.v
  read_slang --top top vendor/open-pocket-gbc/gowin_prims.v vendor/sd-reader/*.v vendor/open-pocket-gbc/*.sv rtl/*.sv
  synth_gowin -top top -family gw2a -json build/synth.json
' > build/synth.stdout
nextpnr-himbaechel --freq 27 --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C \
    --json build/synth.json --write build/pnr.json --vopt cst=rtl/nano20k.cst \
    --pre-pack rtl/place.py --sdc rtl/clocks.sdc -l build/route.log
gowin_pack -d GW2A-18C --mspi_as_gpio -o build/gba-nano20k.fs build/pnr.json
