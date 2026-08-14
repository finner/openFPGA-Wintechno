# ROM layout — Magical Cat Adventure (`mcatadv`, English/World set)

## Source regions (MAME `src/mame/misc/mcatadv.cpp`, `ROM_START(mcatadv)`)

| MAME region | Size | Files | Layout |
|---|---|---|---|
| `maincpu` | 0x100000 (1 MiB) | mca-u30e, mca-u29e | 16-bit byte-interleaved (u30e=MSB @ offset 0, u29e=LSB @ offset 1) |
| `soundcpu` | 0x020000 (128 KiB) | u9.bin | linear |
| `sprdata` | 0x800000 declared (`ERASEFF`); 0x500000 populated | mca-u82/83 (1 MiB pair), mca-u84/85 (512 KiB pair), mca-u86e/87e (512 KiB pair) | 3 independent 16-bit byte-interleaved pairs at byte offsets 0x000000, 0x200000, 0x400000 — **0x300000–0x3FFFFF is an unpopulated socket gap** |
| `bg0` | 0x080000 (512 KiB) | mca-u58.bin | linear |
| `bg1` | 0x280000 (2.5 MiB) | mca-u60.bin, mca-u61.bin, mca-u100 | linear concat, in that order |
| `ymsnd:adpcma` | 0x080000 (512 KiB) | mca-u53.bin | linear |

All 14 files verified against MAME's CRC32 table (see `scripts/build_mcatadv_roms.py`
`GAMES["mcatadv"]` catalog) — confirmed exact match, correct set.

## Packed `game.rom` layout (Phase 1 — this is the single-slot upload the openFPGA
data loader receives; not yet the Pocket SDRAM/CRAM destination map, which is
Phase 2 work once the memory controllers are wired to a real CPU)

Contiguous concatenation, no padding, in MAME's own `ROM_START` region order:

| Region | Offset | Size | Source |
|---|---|---|---|
| PROG | `0x0000000` | `0x0100000` (1 MiB) | maincpu, interleaved |
| Z80  | `0x0100000` | `0x0020000` (128 KiB) | soundcpu, linear |
| SPR  | `0x0120000` | `0x0500000` (5 MiB) | sprdata, 3x interleaved pairs + 1 MiB gap (0xFF-filled) |
| BG0  | `0x0620000` | `0x0080000` (512 KiB) | bg0, linear |
| BG1  | `0x06A0000` | `0x0280000` (2.5 MiB) | bg1, linear |
| ADPCM| `0x0920000` | `0x0080000` (512 KiB) | ymsnd:adpcma, linear |
| **END** | `0x09A0000` | — | total 10,092,544 bytes (9.625 MiB) |

The SPR gap (0x300000–0x3FFFFF within the SPR region, i.e. packed offset
`0x0420000`–`0x051FFFF`) is filled with `0xFF` to match MAME's
`ROMREGION_ERASEFF` behaviour for the unpopulated U92/U93-equivalent sockets.
Whether the real sprite-mask hardware wraps at the populated 5 MiB or the full
8 MiB declared region is unconfirmed — flagged for Phase 3 when the sprite
renderer is built and can be checked against MAME's `sprmask` behaviour.

## Pocket destination (current)

| Region | Packed offset | Destination |
|---|---|---|
| PROG | `0x000000` | SDRAM |
| Z80 | `0x100000` | **BRAM** in `mcatadv_sound` (48 KiB used; rest of image empty) |
| SPR | `0x120000` | **CRAM1** local 0 (5 MiB, dedicated) |
| BG0+BG1 | `0x620000` | **CRAM0** local 0 (3 MiB; BG1 at local `0x080000`) |
| ADPCM | `0x920000` | not loaded yet (FM-only Milestone A; ADPCM next) |

Z80 ROM in BRAM (CRAM0 sharing starved FM). Tile0/1 use linebufs; each line
start clears the write bank so CRAM deadline aborts cannot leave stale columns
(beta.15 right-side bands/fragments).
soundlatch2 auto-acks (0x01) if Z80 is silent ~50µs.
