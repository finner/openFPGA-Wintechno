#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
rtl=src/fpga/core/rtl
t80=$rtl/cpu/t80
work=sim/work/driver
mkdir -p "$work"
# GHDL requires the block-I/O parity mask to match the 9-bit operand.
sed 's/ioq and x"7"/ioq and "000000111"/' "$t80/T80.vhd" > "$work/T80.vhd"
"${GHDL:-ghdl}" --synth --std=08 -fsynopsys --latches --out=verilog \
  "$t80"/{T80_Pack,T80_ALU,T80_Reg,T80_MCode}.vhd "$work/T80.vhd" \
  "$t80/T80s.vhd" -e T80s > "$work/t80s.v"
sources=()
while read -r file; do
  sources+=("$rtl/jt12/$file")
done < <(awk '/_FILE/ {print $(NF-1)}' "$rtl/jt12/jt10_fm_adpcm.qip")
verilator --binary --timing -j 6 --Mdir "$work" --top-module tb_sound_driver \
  -Wno-WIDTH -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-CASEINCOMPLETE \
  -Wno-COMBDLY -Wno-UNOPTFLAT -Wno-LATCH -I"$rtl/jt12" \
  "${sources[@]}" "$work/t80s.v" "$rtl/mcatadv/mcatadv_sound.sv" sim/tb_sound_driver.sv
"$work/Vtb_sound_driver" "$@"
