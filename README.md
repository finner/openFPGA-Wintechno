# openFPGA Magical Cat Adventure

Analogue Pocket core for Wintechno **LINDA** hardware — *Magical Cat Adventure* / *Catt* (1993) and *Nostradamus* (Face, 1993). Reference: [MAME `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

**Core version:** `0.3.0-alpha.16` (2026-08-12)

## Status

| Component | Status |
|-----------|--------|
| 68000 (fx68k) + program ROM in SDRAM | Working — boots, runs levels |
| Tilemaps (038-style) + sprites + palette | Partial — gameplay visible, some glitches |
| BG1 lineram / rowselect (title papyrus panel) | Disabled (causes post-title black) |
| Z80 + YM2610 sound | Not implemented (silent) |
| Pocket I2S | Wired, outputs silence |

### Known issues (0.3.0-alpha.16)

- **Forest of Charms** beige papyrus / jungle BG incomplete (BG1 lineram disabled — enabling it blacks out after the title)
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
```

Sibling project (Wolf Unit shell only): [openFPGA-PocketWofl](https://github.com/finner/openFPGA-PocketWofl) — different game/hardware, no shared game RTL.

## License

GNU GPL-3.0 — see [LICENSE](LICENSE).
