# openFPGA Magical Cat Adventure

Analogue Pocket core for Wintechno **LINDA** hardware — *Magical Cat Adventure* / *Catt* (1993). Reference: [MAME `mcatadv.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/misc/mcatadv.cpp).

**Stable release:** [0.3.1](https://github.com/finner/openFPGA-Wintechno/releases/tag/v0.3.1) (2026-12-21) · [Changelog](CHANGELOG.md)

The level 1 opening glitch is fixed, and sound effects are restored. Upgrading from 0.3.0 or beta.27 does not require rebuilding your ROMs.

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
| Z80 + YM2610 FM (jt10) | Working — music and synthesized effects |
| YM2610 ADPCM-A samples | Working — sampled effects including jump and coin |
| SSG (JT49) | Enabled in the mono mix |
| Pocket I2S | Working |

### Known issues

- Later in level 1, a busy scene can still show a rectangular block of sprite fragments
- Tile rowscroll and rowselect still use the global scroll values

### Audio and regression tests

The core mixes FM, ADPCM-A samples and JT49 SSG to mono on both Pocket
outputs, matching the arcade board. Run `bash sim/test_audio.sh` with
Verilator 5 to check six simultaneous sample voices, sprite priority, FM,
SSG and mixer saturation without game ROMs.

`bash sim/test_sound_driver.sh` also needs GHDL 6.1 and a local packed
`game.rom` in `dist/Assets/mcatadv/finn2k1.MCatAdv/` (or pass
`+rom=/path/to/image.rom`). It boots the T80 and checks that real sound
commands read bank 4 and produce both sampled and FM effects.

`bash sim/test_video.sh` checks tile and sprite priority, frame-to-frame
scene changes, and recovery after a late graphics read.

## Hardware

- **CPU:** 68000 @ ~16 MHz (Wolf PLL shell)
- **Sound:** Z80 @ 4 MHz + YM2610 @ 8 MHz (FM + ADPCM-A + SSG; ADPCM-B unused)
- **Video:** Two NEC 038 tilemaps (512×512, 16×16 tiles, lineram rowscroll/rowselect) + Face FX1037 sprites, 320×224 visible
- **ROM layout:** [docs/MEMORY_MAP.md](docs/MEMORY_MAP.md) · packer: `scripts/build_mcatadv_roms.py`
  - Z80 program ROM → on-chip BRAM (64 KiB, banks 0, 1, 2 and 4)
  - BG tiles → CRAM0 local 0 (BG1 @ `0x100000`)
  - Sprites → CRAM1 local 0; ADPCM-A ROM → CRAM1 local `0x500000`

## Build

Requires Docker Desktop (Apple Silicon: `didiermalenfant/quartus:22.1-apple-silicon`).

```bash
./scripts/build.sh
```

Output: `dist/Cores/finn2k1.MCatAdv/bitstream.rbf_r`

## Install

**Release zip** (recommended): download [`finn2k1.MCatAdv_0.3.1_20261221.zip`](https://github.com/finner/openFPGA-Wintechno/releases/download/v0.3.1/finn2k1.MCatAdv_0.3.1_20261221.zip) and unzip onto the **root** of the Pocket SD card (merge `Cores/`, `Platforms/`, `Assets/`). Keep your existing packed ROMs under `Assets/mcatadv/finn2k1.MCatAdv/` or add them as described below.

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
src/fpga/core/rtl/jt49/hdl/   JT49 SSG
src/fpga/core/rtl/cpu/t80/    T80 Z80
```

Sibling project (Wolf Unit shell only): [openFPGA-PocketWofl](https://github.com/finner/openFPGA-PocketWofl) — different game/hardware, no shared game RTL.

## License

GNU GPL-3.0 — see [LICENSE](LICENSE). JT12 / JT49 / T80 retain their upstream licenses under `src/fpga/core/rtl/`.
