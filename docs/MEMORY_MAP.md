# ROM layout — Magical Cat Adventure / Catt

Unified packed image for `mcatadv` (World), `mcatadvj` (Japan), and `catt` (Japan). Region sizes match
the larger of the two sets; smaller ROMs are padded with `0xFF`.

## Source regions (MAME `src/mame/misc/mcatadv.cpp`)

| MAME region | mcatadv | catt | Notes |
|---|---|---|---|
| `maincpu` | mca-u30e/u29e (1 MiB) | u30/u29 (Japan) | catt-u30/u29 | interleaved |
| `soundcpu` | u9.bin (128 KiB) | same | same (parent) | shared |
| `sprdata` | 5 MiB w/ 1 MiB FF gap after u84/u85 | u86/u87 in pair 3 | u84/u85 fill gap | |
| `bg0` | mca-u58 (512 KiB) | same (parent) | u58 (1 MiB) | pack always 1 MiB |
| `bg1` | mca-u60/61/100 (2.5 MiB) | u100.bin differs | same (parent) | |
| `ymsnd:adpcma` | mca-u53 (512 KiB) | same (parent) | u53 (1 MiB) | pack always 1 MiB |

CRC catalogs live in `scripts/build_mcatadv_roms.py` (`GAMES`).

## Packed `game.rom` / `mcatadvj.rom` / `catt.rom` layout

| Region | Offset | Size | Source |
|---|---|---|---|
| PROG | `0x000000` | `0x100000` (1 MiB) | maincpu, interleaved |
| Z80  | `0x100000` | `0x020000` (128 KiB) | soundcpu |
| SPR  | `0x120000` | `0x500000` (5 MiB) | sprdata |
| BG0  | `0x620000` | `0x100000` (1 MiB) | bg0 (+ pad) |
| BG1  | `0x720000` | `0x280000` (2.5 MiB) | bg1 |
| ADPCM| `0x9A0000` | `0x100000` (1 MiB) | adpcma (+ pad) |
| **END** | `0xAA0000` | — | total 11,141,120 bytes (10.625 MiB) |

## Pocket destination (current)

| Region | Packed offset | Destination |
|---|---|---|
| PROG | `0x000000` | SDRAM |
| Z80 | `0x100000` | **BRAM** in `mcatadv_sound` (48 KiB used; rest of image empty) |
| SPR | `0x120000` | **CRAM1** local 0 (5 MiB, dedicated) |
| BG0+BG1 | `0x620000` | **CRAM0** local 0 (3.5 MiB; BG1 at local `0x100000`) |
| ADPCM | `0x9A0000` | **CRAM0** local `0x380000` (1 MiB) |

Z80 ROM in BRAM (CRAM0 sharing starved FM). Tile0/1 use linebufs; each line
start clears the write bank so CRAM deadline aborts cannot leave stale columns
(beta.15 right-side bands/fragments).
soundlatch2 auto-acks (0x01) if Z80 is silent ~50µs.
CRAM0 read arbiter: GFX preferred; ADPCM-A fills idle slots (CDC to `clk_ym`).
