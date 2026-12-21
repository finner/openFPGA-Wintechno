#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
rtl=src/fpga/core/rtl/mcatadv
work=sim/work/video
mkdir -p "$work"
verilator --binary --timing -j 4 --Mdir "$work" --top-module tb_mcatadv_video \
  -Wno-WIDTH -Wno-PINMISSING "$rtl/mcatadv_tile_render.sv" \
  "$rtl/mcatadv_compositor.sv" sim/tb_mcatadv_video.sv
"$work/Vtb_mcatadv_video"
