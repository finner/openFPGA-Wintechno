# Supported ROM sets — Magical Cat Adventure core

**0.3.1** fixes the brief glitch at the start of level 1. **0.3.0** restored
sound effects on Pocket. The sound-driver simulation also passes with all
three packed images. Existing 0.3.0 and beta.27 ROMs are compatible.

## Quick reference

| Pocket menu title | MAME short name | Parent | MAME zip(s) | Packed ROM | Instance JSON |
|---|---|---|---|---|---|
| Magical Cat Adventure (World) | `mcatadv` | — | `roms/mcatadv.zip` | `game.rom` | `Magical Cat Adventure (World).json` |
| Magical Cat Adventure (Japan) | `mcatadvj` | `mcatadv` | `roms/mcatadvj.zip` + parent | `mcatadvj.rom` | `Magical Cat Adventure (Japan).json` |
| Catt (Japan) | `catt` | `mcatadv` | `roms/catt.zip` + parent | `catt.rom` | `Catt (Japan).json` |

**Not supported yet:** Nostradamus family (`nost`, `nostj`, `nostk`) — different
program ROM, larger bg0/adpcm, and rotated video.

## Building packed ROMs

Place MAME-verified zips under `roms/` (not committed to git). Clone sets only
ship a handful of unique files; the packer merges shared ROMs from `mcatadv.zip`.

```bash
# All three sets → dist/Assets/mcatadv/finn2k1.MCatAdv/
python3 scripts/build_mcatadv_roms.py

# Or one set:
python3 scripts/build_mcatadv_roms.py --game mcatadvj
```

Output layout is identical for every set (10.625 MiB) — see [MEMORY_MAP.md](MEMORY_MAP.md).

## Per-set ROM differences (vs parent `mcatadv`)

### `mcatadv` — Magical Cat Adventure (World)

Full 14-file set in one zip. English program ROM (`mca-u30e` / `mca-u29e`).

### `mcatadvj` — Magical Cat Adventure (Japan)

Clone of `mcatadv`. Unique files in `mcatadvj.zip`:

| File | Region | Notes |
|---|---|---|
| `u30.bin`, `u29.bin` | maincpu | Japanese program |
| `u86.bin`, `u87.bin` | sprdata pair 3 | Replaces `mca-u86e` / `mca-u87e` |
| `u100.bin` | bg1 | Replaces `mca-u100` |

All other ROMs pulled from `mcatadv.zip`.

### `catt` — Catt (Japan)

Clone of `mcatadv`. Unique files in `catt.zip`:

| File | Region | Notes |
|---|---|---|
| `catt-u30.bin`, `catt-u29.bin` | maincpu | Catt program |
| `u84.bin`, `u85.bin` | sprdata pair 2 | 1 MiB each (fills socket gap on World set) |
| `u58.bin` | bg0 | 1 MiB (World uses 512 KiB `mca-u58.bin`, padded in pack) |
| `u53.bin` | adpcma | 1 MiB (World uses 512 KiB `mca-u53.bin`, padded in pack) |

Sprite pair 3 and bg1 use parent `mca-u86e/u87e` and `mca-u60/61/100`.

## Pocket hardware notes

| Area | Result |
|---|---|
| Boot / attract / level select | OK — all three sets |
| In-level gameplay | OK — movement, enemies, scoring |
| FM music | OK |
| Sound effects | Restored in 0.3.0, including sampled and FM effects |
| Graphics | Level 1 opening glitch fixed in 0.3.1. A busy scene later in level 1 can still show sprite fragments |

## Install paths on SD card

```
Cores/finn2k1.MCatAdv/          bitstream + core.json
Assets/mcatadv/finn2k1.MCatAdv/  *.json + *.rom (built locally)
Platforms/mcatadv.json
```
