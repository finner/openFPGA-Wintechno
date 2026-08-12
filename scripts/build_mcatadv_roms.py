#!/usr/bin/env python3
"""Build a packed Magical Cat Adventure game.rom from a MAME zip (CRC-verified).

Outputs a single file under dist/Assets/mcatadv/finn2k1.MCatAdv/:
  game.rom  — prog | z80 | spr | bg0 | bg1 | adpcm (see docs/MEMORY_MAP.md)

Pair with the instance JSON in that same folder so Pocket lists
"Magical Cat Adventure (World)". Pass --keep-parts to also write intermediate
prog/spr/bg0/… slices for debug.
"""
from __future__ import annotations

import argparse
import sys
import zipfile
import zlib
from pathlib import Path

# (filename in zip, expected crc32, expected size)
GAMES: dict[str, dict] = {
    "mcatadv": {
        "zip_hint": "mcatadv.zip",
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
        "bg1": [  # linear concat, in this order
            ("mca-u60.bin", 0xC8942614, 0x100000),
            ("mca-u61.bin", 0x51AF66C9, 0x100000),
            ("mca-u100", 0xB273F1B0, 0x80000),
        ],
        "adpcm": [
            ("mca-u53.bin", 0x64C76E05, 0x80000),
        ],
    },
}


def load_zip(zpath: Path) -> dict[str, bytes]:
    """Map lowercased filename -> data, verifying nothing but presence here."""
    out: dict[str, bytes] = {}
    with zipfile.ZipFile(zpath) as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            out[info.filename.lower()] = zf.read(info.filename)
    return out


def take(zipdata: dict[str, bytes], name: str, exp_crc: int, exp_size: int) -> bytes:
    data = zipdata.get(name.lower())
    if data is None:
        raise SystemExit(f"missing {name} in zip")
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


def build_one(zpath: Path, out_root: Path, game: str, keep_parts: bool = False) -> None:
    print(f"Verifying {zpath} ({game}) …")
    zipdata = load_zip(zpath)
    spec = GAMES[game]

    print("\nProgram ROM:")
    p_msb, p_lsb = take_all(zipdata, spec["prog"])
    prog = interleave2(p_msb, p_lsb)

    print("\nZ80 sound program:")
    (z80,) = take_all(zipdata, spec["z80"])

    print("\nSprite data:")
    spr_chunks = []
    for i, pair in enumerate(spec["spr_pairs"]):
        msb, lsb = take_all(zipdata, pair)
        spr_chunks.append(interleave2(msb, lsb))
        if i == spec.get("spr_gap_after_pair"):
            gap = spec["spr_gap_size"]
            print(f"  --  (unpopulated socket gap, {gap} bytes, 0xFF-filled)")
            spr_chunks.append(bytes([0xFF]) * gap)
    spr = b"".join(spr_chunks)

    print("\nbg0 tile ROM:")
    (bg0,) = take_all(zipdata, spec["bg0"])

    print("\nbg1 tile ROM:")
    bg1_parts = take_all(zipdata, spec["bg1"])
    bg1 = b"".join(bg1_parts)

    print("\nYM2610 ADPCM samples:")
    (adpcm,) = take_all(zipdata, spec["adpcm"])

    # Contiguous concatenation, no padding — matches docs/MEMORY_MAP.md exactly.
    game_rom = prog + z80 + spr + bg0 + bg1 + adpcm

    # Write next to the instance JSON (same folder as other cores: Author.CoreName/).
    outdir = out_root
    outdir.mkdir(parents=True, exist_ok=True)
    # Pocket loads game.rom via instance JSON — do not leave slice files in Assets
    # by default (confuses install / pocket-sync).
    parts = {"game.rom": game_rom}
    if keep_parts:
        parts.update({
            "prog.rom": prog,
            "z80.rom": z80,
            "spr.rom": spr,
            "bg0.rom": bg0,
            "bg1.rom": bg1,
            "adpcm.rom": adpcm,
        })
    print("\nWrote:")
    for name, blob in parts.items():
        p = outdir / name
        p.write_bytes(blob)
        print(f"  {p}  {len(blob)} bytes ({len(blob) / 1048576:.3f} MiB)")
    if not keep_parts:
        for stale in ("prog.rom", "z80.rom", "spr.rom", "bg0.rom", "bg1.rom", "adpcm.rom"):
            sp = outdir / stale
            if sp.is_file():
                sp.unlink()
                print(f"  removed stale {sp}")
        # Remove old nested mcatadv/ game subdir if present
        nested = outdir / game
        if nested.is_dir():
            for sp in nested.glob("*.rom"):
                sp.unlink()
                print(f"  removed stale {sp}")
            try:
                nested.rmdir()
                print(f"  removed empty {nested}")
            except OSError:
                pass


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("zips", nargs="*", default=[], help="zip path(s); default: roms/mcatadv.zip")
    ap.add_argument("--game", choices=sorted(GAMES), default="mcatadv")
    ap.add_argument(
        "-o", "--outdir",
        default="dist/Assets/mcatadv/finn2k1.MCatAdv",
        help="core assets folder (game.rom written here next to instance JSON)",
    )
    ap.add_argument(
        "--keep-parts",
        action="store_true",
        help="also write prog/spr/bg0/… slice files (debug only)",
    )
    args = ap.parse_args()

    zips = [Path(z) for z in args.zips]
    if not zips:
        hint = Path("roms") / GAMES[args.game]["zip_hint"]
        if hint.is_file():
            zips.append(hint)
    if not zips:
        print("error: no zip files found", file=sys.stderr)
        return 1

    out_root = Path(args.outdir)
    for z in zips:
        if not z.is_file():
            print(f"error: {z} not found", file=sys.stderr)
            return 1
        build_one(z, out_root, args.game, keep_parts=args.keep_parts)
        print("PASS\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
