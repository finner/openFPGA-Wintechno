# ROM layout — Magical Cat Adventure / Catt

Unified packed image for `mcatadv`, `mcatadvj`, and `catt`. Region sizes match
the largest set; smaller ROMs are padded with `0xFF`. See [ROMSETS.md](ROMSETS.md)
for zip files, clone merge rules, and Pocket test status.

## Source regions (MAME `src/mame/misc/mcatadv.cpp`)

| MAME region | mcatadv (World) | mcatadvj (Japan) | catt (Japan) |
|---|---|---|---|
| `maincpu` | mca-u30e/u29e | u30/u29 | catt-u30/u29 |
| `soundcpu` | u9.bin | same (parent) | same (parent) |
| `sprdata` | 512K u84/u85 + 1 MiB FF gap | u86/u87 pair 3 | 1 MiB u84/u85, no gap |
| `bg0` | mca-u58 512 KiB → pad | same (parent) | u58 1 MiB |
| `bg1` | mca-u60/61/100 | u100 differs | same (parent) |
| `ymsnd:adpcma` | mca-u53 512 KiB → pad | same (parent) | u53 1 MiB |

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
| Z80 | `0x100000` | **BRAM** in `mcatadv_sound` (64 KiB across four populated banks) |
| SPR | `0x120000` | **CRAM1** local 0 (5 MiB, sprite priority) |
| BG0+BG1 | `0x620000` | **CRAM0** local 0 (3.5 MiB; BG1 at local `0x100000`) |
| ADPCM| `0x9A0000` | **CRAM1** local `0x500000` (1 MiB; past 5 MiB SPR) |

The Z80 ROM retains offsets `0x00000–0x0BFFF` and `0x10000–0x13FFF`.
The latter is bank 4, used for the effect table and sequences, including
FM effects. Banks 3 and 5–7 read as zero. The loader packs the populated
bytes into 40-bit words internally; the 128 KiB file region is unchanged.

Tile0/1 use linebufs; each line
start clears the write bank so CRAM deadline aborts cannot leave stale columns
(beta.15 right-side bands/fragments).
soundlatch2 auto-acks (0x01) if Z80 is silent ~50µs.
CRAM0: tile0/1 only. On CRAM1, ADPCM-A reads use sprite idle time and the
first 256 of 320 mask-clear clocks. The remaining 64 clocks guard the first
sprite fetch. The sound side holds a word-aligned byte offset until the
acknowledgement toggle returns. Even bytes occupy bits 7:0; each byte is
decoded high nibble first.

Each of six voices caches its current and following 16-bit words, with one
queued read per voice. A missing nibble is retried on that voice's next
decode slot without advancing the ADPCM predictor or raising an early end flag.
