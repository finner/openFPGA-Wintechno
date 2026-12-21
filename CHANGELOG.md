# Magical Cat Adventure / Catt — Analogue Pocket

## 0.3.1 — 2026-12-21

Fixes the brief graphical glitch at the start of level 1. **No ROM rebuild is needed when upgrading from 0.3.0.**

### Changes since 0.3.0

- Both tile layers now finish the first scanline before active video starts, and they keep scroll and palette values stable for the frame. This removes the flash at the beginning of level 1.
- Sprites now use their own priority against the tile layers, matching the arcade order more closely. A sprite hidden by a higher-priority tile no longer stays painted on top.
- Added a video check for tile and sprite priority, scene changes, and recovery after a late graphics read.

### Known issues

Later in level 1, a busy scene can still show a rectangular block of sprite fragments. Tile rowscroll and rowselect still use the global scroll values.

### Install

Extract `finn2k1.MCatAdv_0.3.1_20261221.zip` to the root of the Pocket SD card, merging `Cores/`, `Platforms/` and `Assets/`. Switch cores or power-cycle the Pocket to reload the bitstream. Game ROMs are not included. See the [ROM setup guide](https://github.com/finner/openFPGA-Wintechno/blob/v0.3.1/docs/ROMSETS.md) for first-time installation.

## 0.3.0 — 2026-12-21

First stable release. Sound effects are back on Pocket. **No ROM rebuild is needed when upgrading from beta.27.**

### Changes since 0.3.0-beta.27

- Restored firing, jump and coin sounds. The core now loads Z80 ROM bank 4, which contains the missing effect tables and sequences.
- Enabled all six YM2610 ADPCM-A sample voices and the JT49 sound generator. Music and effects play in the original mono mix on both Pocket outputs.
- Buffered sample reads so sprites keep priority when accessing shared memory.
- Moved sprite scanlines to dedicated FPGA memory, preserving the original palette colors and freeing logic for audio.
- Added automated checks for game sound commands on World, Japan and Catt, simultaneous sample playback, and sprite output.

### Known issues

A brief graphical glitch can appear at the start of level 1. Busy scenes can still show occasional tile or sprite glitches, and tile/sprite priority differs from MAME.

### Install

Extract `finn2k1.MCatAdv_0.3.0_20261221.zip` to the root of the Pocket SD card, merging `Cores/`, `Platforms/` and `Assets/`. Switch cores or power-cycle the Pocket to reload the bitstream. Game ROMs are not included. See the [ROM setup guide](https://github.com/finner/openFPGA-Wintechno/blob/v0.3.0/docs/ROMSETS.md) for first-time installation.
