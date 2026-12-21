#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
rtl=src/fpga/core/rtl/jt12
work=sim/work/audio
mkdir -p "$work"

# Use the same sources as Quartus. JT12 assumes FPGA power-up zeros.
sources=()
while read -r file; do
  sources+=("$rtl/$file")
done < <(awk '/_FILE/ {print $(NF-1)}' "$rtl/jt10_fm_adpcm.qip")
verilator --binary --timing -j 4 --Mdir "$work" --top-module tb_mcatadv_audio \
  -Wno-WIDTH -Wno-PINMISSING -Wno-TIMESCALEMOD -I"$rtl" \
  "${sources[@]}" "$rtl/../mcatadv/mcatadv_dpram.sv" \
  "$rtl/../mcatadv/mcatadv_sprite_render.sv" sim/tb_mcatadv_audio.sv
"$work/Vtb_mcatadv_audio" "$@"
