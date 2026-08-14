#!/usr/bin/env python3
"""Build packed game.rom image(s) from MAME zip(s) (CRC-verified).

Unified packed layout (both mcatadv and catt) — see docs/MEMORY_MAP.md:

  PROG  0x000000  1 MiB
  Z80   0x100000  128 KiB
  SPR   0x120000  5 MiB
  BG0   0x620000  1 MiB   (mcatadv pads 512 KiB → 1 MiB with 0xFF)
  BG1   0x720000  2.5 MiB
  ADPCM 0x9A0000  1 MiB   (mcatadv pads 512 KiB → 1 MiB with 0xFF)

Outputs under dist/Assets/mcatadv/finn2k1.MCatAdv/:
  game.rom / Magical Cat Adventure (World).json        (mcatadv)
  mcatadvj.rom / Magical Cat Adventure (Japan).json    (mcatadvj)
  catt.rom / Catt (Japan).json                         (catt)

Clone sets pull shared ROMs from roms/mcatadv.zip automatically.
"""
from __future__ import annotations

import argparse
import json
import sys
import zipfile
import zlib
from pathlib import Path

# Region sizes in the packed image (unified for all supported sets)
PACKED_BG0_SIZE = 0x100000
PACKED_ADPCM_SIZE = 0x100000

# (filename in zip, expected crc32, expected size)
GAMES: dict[str, dict] = {
    "mcatadv": {
        "zip_hint": "mcatadv.zip",
        "parent_zip_hint": None,
        "rom_filename": "game.rom",
        "instance_json": "Magical Cat Adventure (World).json",
        "prog": [  # MSB (offset 0) first, LSB (offset 1) second
            ("mca-u30e", 0xC62FBB65, 0x80000),
            ("mca-u29e", 0xCF21227C, 0x80000),
        ],
        "z80": [
            ("u9.bin", 0xFDA05171, 0x20000),
        ],
        # 3 independent interleaved pairs (MSB, LSB), in MAME address order.
        # Gap between pair 2 and pair 3 (0x300000-0x3FFFFF) is unpopulated on
        # the real board — filled with 0xFF here, not sourced from a file.
        "spr_pairs": [
            [("mca-u82.bin", 0x5F01D746, 0x100000), ("mca-u83.bin", 0x4E1BE5A6, 0x100000)],
            [("mca-u84.bin", 0xDF202790, 0x80000), ("mca-u85.bin", 0xA85771D2, 0x80000)],
            [("mca-u86e", 0x017BF1DA, 0x80000), ("mca-u87e", 0xBC9DC9B9, 0x80000)],
        ],
        "spr_gap_after_pair": 1,  # 0-indexed: gap sits after spr_pairs[1] (u84/u85)
        "spr_gap_size": 0x100000,  # between pair 2 and pair 3
        "bg0": [
            ("mca-u58.bin", 0x3A8186E2, 0x80000),
        ],
        "bg1": [
            ("mca-u60.bin", 0xC8942614, 0x100000),
            ("mca-u61.bin", 0x51AF66C9, 0x100000),
            ("mca-u100", 0xB273F1B0, 0x80000),
        ],
        "adpcm": [
            ("mca-u53.bin", 0x64C76E05, 0x80000),
        ],
    },
    "mcatadvj": {
        "zip_hint": "mcatadvj.zip",
        "parent_zip_hint": "mcatadv.zip",  # clone: shared ROMs from parent
        "rom_filename": "mcatadvj.rom",
        "instance_json": "Magical Cat Adventure (Japan).json",
        "prog": [
            ("u30.bin", 0x05762F42, 0x80000),
            ("u29.bin", 0x4C59D648, 0x80000),
        ],
        "z80": [
            ("u9.bin", 0xFDA05171, 0x20000),
        ],
        "spr_pairs": [
            [("mca-u82.bin", 0x5F01D746, 0x100000), ("mca-u83.bin", 0x4E1BE5A6, 0x100000)],
            [("mca-u84.bin", 0xDF202790, 0x80000), ("mca-u85.bin", 0xA85771D2, 0x80000)],
            [("u86.bin", 0x2D3725ED, 0x80000), ("u87.bin", 0x4DDEFE08, 0x80000)],
        ],
        "spr_gap_after_pair": 1,
        "spr_gap_size": 0x100000,
        "bg0": [
            ("mca-u58.bin", 0x3A8186E2, 0x80000),
        ],
        "bg1": [
            ("mca-u60.bin", 0xC8942614, 0x100000),
            ("mca-u61.bin", 0x51AF66C9, 0x100000),
            ("u100.bin", 0xE2C311DA, 0x80000),
        ],
        "adpcm": [
            ("mca-u53.bin", 0x64C76E05, 0x80000),
        ],
    },
    "catt": {
        "zip_hint": "catt.zip",
        "parent_zip_hint": "mcatadv.zip",  # clone: shared ROMs from parent
        "rom_filename": "catt.rom",
        "instance_json": "Catt (Japan).json",
        "prog": [
            ("catt-u30.bin", 0x8C921E1E, 0x80000),
            ("catt-u29.bin", 0xE725AF6D, 0x80000),
        ],
        "z80": [
            ("u9.bin", 0xFDA05171, 0x20000),
        ],
        # u84/u85 are 1 MiB each — they fill 0x200000-0x3FFFFF (no FF gap).
        "spr_pairs": [
            [("mca-u82.bin", 0x5F01D746, 0x100000), ("mca-u83.bin", 0x4E1BE5A6, 0x100000)],
            [("u84.bin", 0x843FD624, 0x100000), ("u85.bin", 0x5EE7B628, 0x100000)],
            [("mca-u86e", 0x017BF1DA, 0x80000), ("mca-u87e", 0xBC9DC9B9, 0x80000)],
        ],
        "spr_gap_after_pair": None,
        "spr_gap_size": 0,
        "bg0": [
            ("u58.bin", 0x73C9343A, 0x100000),
        ],
        "bg1": [
            ("mca-u60.bin", 0xC8942614, 0x100000),
            ("mca-u61.bin", 0x51AF66C9, 0x100000),
            ("mca-u100", 0xB273F1B0, 0x80000),
        ],
        "adpcm": [
            ("u53.bin", 0x99F2A624, 0x100000),
        ],
    },
}


def load_zip(zpath: Path) -> dict[str, bytes]:
    """Map lowercased filename -> data."""
    out: dict[str, bytes] = {}
    with zipfile.ZipFile(zpath) as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            # basename only (ignore folder prefixes in some zips)
            name = Path(info.filename).name.lower()
            out[name] = zf.read(info.filename)
    return out


def load_zips(paths: list[Path]) -> dict[str, bytes]:
    """Merge zips left→right (later entries override)."""
    out: dict[str, bytes] = {}
    for p in paths:
        print(f"  reading {p}")
        out.update(load_zip(p))
    return out


def take(zipdata: dict[str, bytes], name: str, exp_crc: int, exp_size: int) -> bytes:
    data = zipdata.get(name.lower())
    if data is None:
        raise SystemExit(f"missing {name} in zip(s)")
    if len(data) != exp_size:
        raise SystemExit(f"{name}: size {len(data)} != {exp_size:#x}")
    crc = zlib.crc32(data) & 0xFFFFFFFF
    if crc != exp_crc:
        raise SystemExit(f"{name}: crc32 {crc:08x} != {exp_crc:08x}")
    print(f"  OK  {name:14}  {exp_crc:08x}  {exp_size:7} ({exp_size / 1024:.0f} KiB)")
    return data


def take_all(zipdata: dict[str, bytes], catalog: list[tuple[str, int, int]]) -> list[bytes]:
    return [take(zipdata, name, crc, size) for name, crc, size in catalog]


def interleave2(msb: bytes, lsb: bytes) -> bytes:
    assert len(msb) == len(lsb), (len(msb), len(lsb))
    out = bytearray(len(msb) * 2)
    out[0::2] = msb
    out[1::2] = lsb
    return bytes(out)


def pad_to(blob: bytes, size: int, fill: int = 0xFF) -> bytes:
    if len(blob) > size:
        raise SystemExit(f"region too large: {len(blob):#x} > {size:#x}")
    if len(blob) == size:
        return blob
    print(f"  --  pad {len(blob):#x} → {size:#x} (0x{fill:02X})")
    return blob + bytes([fill]) * (size - len(blob))


def write_instance_json(path: Path, rom_filename: str) -> None:
    doc = {
        "instance": {
            "magic": "APF_VER_1",
            "variant_select": {"id": 0, "select": False},
            "data_path": "",
            "data_slots": [{"id": 1, "filename": rom_filename}],
        }
    }
    path.write_text(json.dumps(doc, indent="\t") + "\n", encoding="utf-8")
    print(f"  {path}")


def build_one(zpaths: list[Path], out_root: Path, game: str, keep_parts: bool = False) -> None:
    print(f"Verifying {game} from {[str(z) for z in zpaths]} …")
    zipdata = load_zips(zpaths)
    spec = GAMES[game]

    print("\nProgram ROM:")
    p_msb, p_lsb = take_all(zipdata, spec["prog"])
    prog = interleave2(p_msb, p_lsb)

    print("\nZ80 sound program:")
    (z80,) = take_all(zipdata, spec["z80"])

    print("\nSprite data:")
    spr_chunks = []
    gap_after = spec.get("spr_gap_after_pair")
    for i, pair in enumerate(spec["spr_pairs"]):
        msb, lsb = take_all(zipdata, pair)
        spr_chunks.append(interleave2(msb, lsb))
        if gap_after is not None and i == gap_after:
            gap = spec["spr_gap_size"]
            print(f"  --  (unpopulated socket gap, {gap} bytes, 0xFF-filled)")
            spr_chunks.append(bytes([0xFF]) * gap)
    spr = b"".join(spr_chunks)
    if len(spr) != 0x500000:
        raise SystemExit(f"SPR packed size {len(spr):#x} != 0x500000")

    print("\nbg0 tile ROM:")
    bg0 = pad_to(b"".join(take_all(zipdata, spec["bg0"])), PACKED_BG0_SIZE)

    print("\nbg1 tile ROM:")
    bg1 = b"".join(take_all(zipdata, spec["bg1"]))

    print("\nYM2610 ADPCM samples:")
    adpcm = pad_to(b"".join(take_all(zipdata, spec["adpcm"])), PACKED_ADPCM_SIZE)

    game_rom = prog + z80 + spr + bg0 + bg1 + adpcm
    expect = 0xAA0000
    if len(game_rom) != expect:
        raise SystemExit(f"packed size {len(game_rom):#x} != {expect:#x}")

    outdir = out_root
    outdir.mkdir(parents=True, exist_ok=True)
    rom_name = spec["rom_filename"]
    parts = {rom_name: game_rom}
    if keep_parts:
        parts.update({
            f"{game}-prog.rom": prog,
            f"{game}-z80.rom": z80,
            f"{game}-spr.rom": spr,
            f"{game}-bg0.rom": bg0,
            f"{game}-bg1.rom": bg1,
            f"{game}-adpcm.rom": adpcm,
        })
    print("\nWrote:")
    for name, blob in parts.items():
        p = outdir / name
        p.write_bytes(blob)
        print(f"  {p}  {len(blob)} bytes ({len(blob) / 1048576:.3f} MiB)")

    write_instance_json(outdir / spec["instance_json"], rom_name)

    if not keep_parts:
        for stale in ("prog.rom", "z80.rom", "spr.rom", "bg0.rom", "bg1.rom", "adpcm.rom"):
            sp = outdir / stale
            if sp.is_file():
                sp.unlink()
                print(f"  removed stale {sp}")


def resolve_zips(game: str, explicit: list[Path]) -> list[Path]:
    if explicit:
        return explicit
    spec = GAMES[game]
    paths: list[Path] = []
    parent = spec.get("parent_zip_hint")
    if parent:
        pp = Path("roms") / parent
        if not pp.is_file():
            raise SystemExit(f"catt needs parent set at {pp}")
        paths.append(pp)
    hint = Path("roms") / spec["zip_hint"]
    if not hint.is_file():
        raise SystemExit(f"missing {hint}")
    paths.append(hint)
    return paths


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("zips", nargs="*", default=[], help="zip path(s); default: roms/<game>.zip (+ parent)")
    ap.add_argument(
        "--game",
        choices=sorted(GAMES) + ["all"],
        default="all",
        help="which set to build (default: all)",
    )
    ap.add_argument(
        "-o", "--outdir",
        default="dist/Assets/mcatadv/finn2k1.MCatAdv",
        help="core assets folder",
    )
    ap.add_argument(
        "--keep-parts",
        action="store_true",
        help="also write per-region slice files (debug only)",
    )
    args = ap.parse_args()

    games = sorted(GAMES) if args.game == "all" else [args.game]
    out_root = Path(args.outdir)
    explicit = [Path(z) for z in args.zips]

    for game in games:
        zips = resolve_zips(game, explicit if args.game != "all" else [])
        if args.game == "all" and explicit:
            # With --game all, ignore positional zips and use roms/ defaults
            zips = resolve_zips(game, [])
        for z in zips:
            if not z.is_file():
                print(f"error: {z} not found", file=sys.stderr)
                return 1
        build_one(zips, out_root, game, keep_parts=args.keep_parts)
        print("PASS\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
