# openFPGA Magical Cat Adventure

Wintechno **LINDA** arcade hardware for the [Analogue Pocket](https://www.analogue.co/pocket).

Port target: *Magical Cat Adventure* / *Catt* (Wintechno, 1993) and *Nostradamus* (Face, 1993) —
same board family, per [MAME's `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

## Status

**0.0.1-skeleton** — Phase-0 scaffold only: PLL, APF bridge, colour-bar test pattern,
silent audio, ROM-download byte counter. **No 68000 / Z80 / YM2610 / tilemap / sprite
RTL yet.** See [docs/BRINGUP.md](docs/BRINGUP.md).

This repo mirrors the layout of the sibling
[openFPGA-PocketWofl](https://github.com/finn2k1/openFPGA-PocketWofl) (Wolf Unit)
project (`dist/`, `src/fpga/apf`, `src/fpga/core`, `scripts/build.sh`), but is an
entirely separate core and repo — different hardware, different game, no shared RTL.
The generic openFPGA/APF glue (`src/fpga/apf/`, `core_bridge_cmd.v`, `data_loader.sv`,
`sync_fifo.sv`, `sound_i2s.sv`, `pin_ddio_clk.v`, `scripts/reverse_rbf.py`) started
as copies from that project since none of it is Wolf-specific.

## Hardware overview

- Main CPU: 68000 @ 16 MHz
- Sound CPU: Z80 @ 4 MHz
- Sound chip: YM2610 (compatible with YMF286-K on original PCB)
- Video: two NEC "038" tilemap generators (512x512, 8x8/16x16 tiles, row-scroll/
  row-select) + one Face FX1037 sprite layer. No blitter/DMA — CPU pokes VRAM,
  video free-runs. 320x224 visible.
- No known MiSTer/openFPGA donor core for this exact board. The 038 tilemap chip
  is shared with Cave's shooter boards (DonPachi, DoDonPachi, ESP Ra.De, Guwange);
  [MiSTer-devel/Arcade-Cave_MiSTer](https://github.com/MiSTer-devel/Arcade-Cave_MiSTer)
  (Chisel-based) is the reference for that chip's behaviour. The FX1037 sprite
  generator has no FPGA precedent and is being modelled directly from MAME.

## Build

Requires Docker Desktop (Apple Silicon: `didiermalenfant/quartus:22.1-apple-silicon`).

```bash
./scripts/build.sh
```

Output: `dist/Cores/finn2k1.MCatAdv/bitstream.rbf_r`

## Install (once there's a real bitstream)

1. Copy `dist/` onto the Pocket SD card root.
2. openFPGA → **MCatAdv**. At this phase you'll see colour bars, nothing else.

ROM data is **not** included.

## License

GNU GPL-3.0 (see `LICENSE`).
