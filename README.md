# openFPGA Magical Cat Adventure

Analogue Pocket core for Wintechno **LINDA** hardware — *Magical Cat Adventure* / *Catt* (1993) and *Nostradamus* (Face, 1993). Reference: [MAME `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

**Core version:** `0.3.0-beta.27` (2026-08-16)

## Supported games

| Pocket title | MAME set | Packed ROM |
|---|---|---|
| Magical Cat Adventure (World) | `mcatadv` | `game.rom` |
| Magical Cat Adventure (Japan) | `mcatadvj` | `mcatadvj.rom` |
| Catt (Japan) | `catt` | `catt.rom` |

Full ROM-set details, zip requirements, and clone/parent merge rules:
**[docs/ROMSETS.md](docs/ROMSETS.md)**.

Build all three from MAME zips in `roms/`:

```bash
python3 scripts/build_mcatadv_roms.py
```

## Status

| Component | Status |
|-----------|--------|
| 68000 (fx68k) + program ROM in SDRAM | Working — boots, runs levels (all 3 sets) |
| Tilemaps (038-style) + sprites + palette | Working — title, select, Forest card, gameplay |
| Sprite line throughput (word cache / skips) | Working — full ADVENTURE ribbon, papyrus, menu text |
| Z80 + YM2610 FM (jt10) | Working — background music on Pocket |
| YM2610 ADPCM-A samples | **Not working on hardware** — jump/shoot/coin/meow SFX silent |
| Pocket I2S | Working |

### Known issues (0.3.0-beta.27, Pocket-tested)

- **No sample SFX** — FM music only; ADPCM-A is muted in the mix (partial ROM fetches caused ticks/cracks). Jump/shoot/coin/meow stay silent
- **Level 1 opening glitch** — brief instant graphical corruption at the very start of level 1 on World, Japan, and Catt; may appear elsewhere later
- Occasional tile/sprite glitches under heavy mid-level load (linebuf deadline / sprite budget)
- Tile vs sprite priority is simplified vs MAME
- SSG (jt49) omitted for Cyclone V fit (~100% ALMs)

## Hardware

- **CPU:** 68000 @ ~16 MHz (Wolf PLL shell)
- **Sound:** Z80 @ 4 MHz + YM2610 (FM + ADPCM-A via jt10; ADPCM-B unused)
- **Video:** Two NEC 038 tilemaps (512×512, 16×16 tiles, lineram rowscroll/rowselect) + Face FX1037 sprites, 320×224 visible
- **ROM layout:** [docs/MEMORY_MAP.md](docs/MEMORY_MAP.md) · packer: `scripts/build_mcatadv_roms.py`
  - Z80 program ROM → on-chip BRAM (48 KiB used)
  - BG tiles → CRAM0 local 0 (BG1 @ `0x100000`)
  - Sprites → CRAM1 local 0; ADPCM-A ROM → CRAM1 local `0x500000` (muted in mix)

## Build

Requires Docker Desktop (Apple Silicon: `didiermalenfant/quartus:22.1-apple-silicon`).

```bash
./scripts/build.sh
```

Output: `dist/Cores/finn2k1.MCatAdv/bitstream.rbf_r`

## Install

**Release zip** (recommended): download [`finn2k1.MCatAdv_0.3.0-beta.27_20260816.zip`](https://github.com/finner/openFPGA-Wintechno/releases/tag/v0.3.0-beta.27) and unzip onto the **root** of the Pocket SD card (merge `Cores/`, `Platforms/`, `Assets/`). Then add packed ROMs under `Assets/mcatadv/finn2k1.MCatAdv/` (see below).

Or copy from a local build:

1. Copy `dist/Cores/finn2k1.MCatAdv/` to the SD card under `Cores/`.
2. Copy `dist/Assets/mcatadv/finn2k1.MCatAdv/` (instance JSONs + packed ROMs) under `Assets/mcatadv/`. **ROM binaries not in git / not in the release zip** — run `python3 scripts/build_mcatadv_roms.py` after placing MAME zips in `roms/`.
3. Copy `dist/Platforms/mcatadv.json` under `Platforms/`, and `dist/Platforms/_images/mcatadv.bin` under `Platforms/_images/` (banner shown in Pocket OS / Pocket Sync).
4. Eject SD → openFPGA → **Magical Cat Adventure** → pick a game (see table above).
5. After a bitstream update, switch cores or power-cycle so the Pocket reloads it.

Rebuild Pocket art (`icon.bin` + platform banner) with `python3 scripts/make_pocket_art.py`.  
Rebuild the install zip locally with `./scripts/package_release.sh` (output under `releases/`).

## Controls

Standard Pocket mapping (active-low, MAME layout): d-pad, A/B fire/jump, Start, Select = coin.

## Project layout

```
dist/Cores/finn2k1.MCatAdv/   Pocket core package (bitstream, core.json, …)
dist/Assets/mcatadv/…/         Instance JSONs (ROMs built locally)
docs/ROMSETS.md               Supported MAME sets + Pocket test notes
docs/MEMORY_MAP.md            Packed image layout
scripts/build.sh              Quartus via Docker
scripts/build_mcatadv_roms.py Pack ROMs from MAME zips
src/fpga/core/                Core top + mcatadv RTL
src/fpga/core/rtl/jt12/       JT12 YM2610 (FM + ADPCM-A QIP)
src/fpga/core/rtl/cpu/t80/    T80 Z80
```

Sibling project (Wolf Unit shell only): [openFPGA-PocketWofl](https://github.com/finner/openFPGA-PocketWofl) — different game/hardware, no shared game RTL.

## License

GNU GPL-3.0 — see [LICENSE](LICENSE). JT12 / T80 retain their upstream licenses under `src/fpga/core/rtl/`.
