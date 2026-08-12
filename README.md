# openFPGA Magical Cat Adventure

Analogue Pocket core for Wintechno **LINDA** hardware — *Magical Cat Adventure* / *Catt* (1993) and *Nostradamus* (Face, 1993). Reference: [MAME `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

**Core version:** `0.3.0-alpha.12` (2026-08-12)

## Status

| Component | Status |
|-----------|--------|
| 68000 (fx68k) + program ROM in SDRAM | Working — boots, runs levels |
| Tilemaps (038-style) + sprites + palette | Partial — gameplay visible, some glitches |
| BG1 lineram / rowselect (title papyrus panel) | In progress |
| Z80 + YM2610 sound | Not implemented (silent) |
| Pocket I2S | Wired, outputs silence |

### Known issues (0.3.0-alpha.12)

- Cat **head** can disappear when jumping (multi-part sprite layering — fix in progress)
- **Forest of Charms** beige papyrus title panel may be missing (BG1 rowselect)
- Minor tile seams / scroll glitches during gameplay
- No sound

## Hardware

- **CPU:** 68000 @ ~20 MHz (Wolf PLL shell; target 16 MHz)
- **Sound:** Z80 @ 4 MHz + YM2610 (not emulated yet)
- **Video:** Two NEC 038 tilemaps (512×512, 16×16 tiles, lineram rowscroll/rowselect) + Face FX1037 sprites, 320×224 visible
- **ROM layout:** See [docs/MEMORY_MAP.md](docs/MEMORY_MAP.md) and `scripts/build_mcatadv_roms.py`

## Build

Requires Docker Desktop (Apple Silicon: `didiermalenfant/quartus:22.1-apple-silicon`).

```bash
./scripts/build.sh
```

Output: `dist/Cores/finn2k1.MCatAdv/bitstream.rbf_r`

After building, copy `dist/` to the Pocket SD card root (or only `Cores/finn2k1.MCatAdv/`).

## Install

1. Copy `dist/Cores/finn2k1.MCatAdv/` to the SD card under `Cores/`.
2. Place a packed `game.rom` on the SD card (see `data.json` / ROM builder script). **ROM not included.**
3. Eject SD, open Analogue Pocket → openFPGA → **Magical Cat Adventure** (or **MCatAdv**).
4. If you updated the bitstream, switch to another core and back (or power-cycle) so the Pocket reloads it.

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
```

Sibling project (Wolf Unit shell only): [openFPGA-PocketWofl](https://github.com/finner/openFPGA-PocketWofl) — different game/hardware, no shared game RTL.

## License

GNU GPL-3.0 — see [LICENSE](LICENSE).
