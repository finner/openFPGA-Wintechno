# Magical Cat Adventure / Catt — Analogue Pocket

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
