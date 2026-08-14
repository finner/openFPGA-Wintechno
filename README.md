# openFPGA Magical Cat Adventure

Analogue Pocket core for Wintechno **LINDA** hardware — *Magical Cat Adventure* / *Catt* (1993) and *Nostradamus* (Face, 1993). Reference: [MAME `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

**Core version:** `0.3.0-beta.17` (2026-08-14)

## Status

| Component | Status |
|-----------|--------|
| 68000 (fx68k) + program ROM in SDRAM | Working — boots, runs levels |
| Tilemaps (038-style) + sprites + palette | Working — title, select, Forest card, gameplay |
| Sprite line throughput (word cache / skips) | Working — full ADVENTURE ribbon, papyrus, menu text |
| Z80 + YM2610 FM (jt10) | Working — background music / FM channels |
| YM2610 ADPCM-A samples | Not yet — meow / jump / shot SFX + drum/bass body missing |
| Pocket I2S | Working |

### Known issues (0.3.0-beta.17)

- **No sample SFX / thin music** — ADPCM-A ROM and engines are stubbed for Cyclone V fit; FM-only path is live
- Occasional tile/sprite glitches under heavy mid-level load (linebuf deadline / sprite budget)
- Tile vs sprite priority is simplified vs MAME

## Hardware

- **CPU:** 68000 @ ~16 MHz (Wolf PLL shell)
- **Sound:** Z80 @ 4 MHz + YM2610 (FM via jt10; ADPCM next)
- **Video:** Two NEC 038 tilemaps (512×512, 16×16 tiles, lineram rowscroll/rowselect) + Face FX1037 sprites, 320×224 visible
- **ROM layout:** See [docs/MEMORY_MAP.md](docs/MEMORY_MAP.md) and `scripts/build_mcatadv_roms.py`
  - Z80 program ROM → on-chip BRAM (48 KiB used)
  - BG tiles → CRAM0, sprites → CRAM1
  - ADPCM → not loaded yet (`0x920000` in packed `game.rom`)

## Build

Requires Docker Desktop (Apple Silicon: `didiermalenfant/quartus:22.1-apple-silicon`).

```bash
./scripts/build.sh
```

Output: `dist/Cores/finn2k1.MCatAdv/bitstream.rbf_r`

After building, copy `dist/` to the Pocket SD card root (or only `Cores/finn2k1.MCatAdv/`).

## Install

1. Copy `dist/Cores/finn2k1.MCatAdv/` to the SD card under `Cores/`.
2. Copy `dist/Assets/mcatadv/finn2k1.MCatAdv/` (instance JSON + `game.rom`) under `Assets/mcatadv/`. **ROM not included in git.**
3. Copy `dist/Platforms/mcatadv.json` under `Platforms/` if needed.
4. Eject SD, open Analogue Pocket → openFPGA → **Magical Cat Adventure** → **Magical Cat Adventure (World)**.
5. If you updated the bitstream, switch to another core and back (or power-cycle) so the Pocket reloads it.

## Controls

Standard Pocket mapping (active-low, MAME layout): d-pad, A/B fire/jump, Start, Select = coin.

## Project layout

```
dist/Cores/finn2k1.MCatAdv/   Pocket core package (bitstream, core.json, …)
docs/                         Bring-up notes, memory map
scripts/build.sh              Quartus via Docker
scripts/build_mcatadv_roms.py Pack ROMs for SDRAM download
src/fpga/apf/                 openFPGA bridge (from Pocket framework)
src/fpga/core/                Core top + mcatadv RTL
src/fpga/core/rtl/jt12/       JT12 YM2610 (FM-only QIP for fit)
src/fpga/core/rtl/cpu/t80/    T80 Z80
```

Sibling project (Wolf Unit shell only): [openFPGA-PocketWofl](https://github.com/finner/openFPGA-PocketWofl) — different game/hardware, no shared game RTL.

## License

GNU GPL-3.0 — see [LICENSE](LICENSE). JT12 / T80 retain their upstream licenses under `src/fpga/core/rtl/`.
