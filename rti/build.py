#!/usr/bin/env python3
"""Build dist/octavio.rtidriver from src/.

A .rtidriver is a Microsoft Compound File (MS-CFB, version 3) holding the
manifest and XML descriptors as plain streams, and the scripts and help text
zlib-compressed (layout read from published RTI drivers). The writer below
follows the public MS-CFB specification; no RTI tool is needed.
"""

from __future__ import annotations

import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).parent
DRIVER_ID = "{6c1f2d84-3b9e-4a7d-8f25-0e9b7c4a1d63}"
VERSION = "1.1"

SECTOR, MINI, CUTOFF = 512, 64, 4096
FREE, END, FATSECT, NOSTREAM = 0xFFFFFFFF, 0xFFFFFFFE, 0xFFFFFFFD, 0xFFFFFFFF


def manifest(js_size: int, rtf_size: int) -> bytes:
    return (
        "<?xml version='1.0' encoding='utf-8' ?>\n<driverManifest>\n"
        '<driver author="Octavio" configSettingsStream="ConfigSettings.xml" copyright="Octavio 2026" '
        'deviceManufacturer="Octavio" deviceModel="Bridge, StreamG2" '
        f'driverVersion="{VERSION}" helpTextStream="instructions.rtf" helpTextStreamSize="{rtf_size}" '
        f'id="{DRIVER_ID}" minimumRuntimeVersion="1" minimumSoftwareVersion="9.7" '
        'name="Octavio Bridge and StreamG2" processorType="XP-8" systemEventsStream="SystemEvents.xml" '
        'systemFunctionsStream="SystemFunctions.xml" systemVariablesStream="SystemVariables.xml">\n'
        f'\t\t<processorScript size="{js_size}" stream="octavio.js"/>\n'
        "\t</driver>\n</driverManifest>\n"
    ).encode("utf-8")


# --- MS-CFB writer -------------------------------------------------------------


def _key(name: str):
    # Sibling order: shorter names first, then upper-case code units.
    return (len(name), name.upper())


def _tree(entries: list[int], names: dict[int, str], left: dict, right: dict) -> int:
    """Balanced binary search tree over entry ids; returns the root id."""
    if not entries:
        return NOSTREAM
    entries = sorted(entries, key=lambda i: _key(names[i]))
    mid = len(entries) // 2
    root = entries[mid]
    left[root] = _tree(entries[:mid], names, left, right)
    right[root] = _tree(entries[mid + 1 :], names, left, right)
    return root


def _dir_entry(name: str, kind: int, left: int, right: int, child: int, start: int, size: int) -> bytes:
    raw = name.encode("utf-16-le")
    name_field = (raw + b"\0\0").ljust(64, b"\0") if name else b"\0" * 64
    name_len = len(raw) + 2 if name else 0
    return (
        name_field
        + struct.pack("<HBB", name_len, kind, 1)  # 1 = black
        + struct.pack("<III", left, right, child)
        + b"\0" * 16  # CLSID
        + struct.pack("<I", 0)  # state bits
        + b"\0" * 16  # creation and modification times
        + struct.pack("<IQ", start, size)
    )


def write_cfb(streams: list[tuple[str, bytes]]) -> bytes:
    small = [(n, d) for n, d in streams if len(d) < CUTOFF]
    large = [(n, d) for n, d in streams if len(d) >= CUTOFF]

    # Mini stream: small streams in 64-byte mini sectors, chained in the MiniFAT.
    ministream, minifat, mini_start = b"", [], {}
    for name, data in small:
        count = max(1, -(-len(data) // MINI))
        mini_start[name] = len(minifat)
        minifat += [len(minifat) + i + 1 for i in range(count - 1)] + [END]
        ministream += data.ljust(count * MINI, b"\0")

    def nsect(n: int) -> int:
        return -(-n // SECTOR)

    # Sector plan: mini stream, large streams, MiniFAT, directory, FAT.
    plan: list[tuple[str, int]] = [("ministream", nsect(len(ministream)))]
    plan += [(name, nsect(len(data))) for name, data in large]
    plan.append(("minifat", nsect(len(minifat) * 4)))
    n_entries = 1 + len(streams)
    plan.append(("directory", nsect(n_entries * 128)))
    used = sum(n for _, n in plan)
    n_fat = 1
    while n_fat * (SECTOR // 4) < used + n_fat:
        n_fat += 1
    if n_fat > 109:
        raise ValueError("file too large for a header-only DIFAT")

    starts, fat, pos = {}, [], 0
    for name, count in plan:
        starts[name] = pos if count else END
        fat += [pos + i + 1 for i in range(count - 1)] + ([END] if count else [])
        pos += count
    fat_start = pos
    fat += [FATSECT] * n_fat
    fat += [FREE] * (n_fat * (SECTOR // 4) - len(fat))

    # Directory: root storage, then the streams under it.
    names = {i + 1: name for i, (name, _) in enumerate(streams)}
    left, right = {}, {}
    child = _tree(list(names), names, left, right)
    directory = _dir_entry("Root Entry", 5, NOSTREAM, NOSTREAM, child, starts["ministream"], len(ministream))
    for i, (name, data) in enumerate(streams, 1):
        start = mini_start[name] if len(data) < CUTOFF else starts[name]
        directory += _dir_entry(name, 2, left[i], right[i], NOSTREAM, start, len(data))
    empty = _dir_entry("", 0, NOSTREAM, NOSTREAM, NOSTREAM, 0, 0)
    while len(directory) % SECTOR:
        directory += empty

    difat = [fat_start + i for i in range(n_fat)] + [FREE] * (109 - n_fat)
    header = (
        bytes.fromhex("D0CF11E0A1B11AE1")
        + b"\0" * 16
        + struct.pack("<HHHHH", 0x003E, 3, 0xFFFE, 9, 6)
        + b"\0" * 6
        + struct.pack("<IIIIIIIII", 0, n_fat, starts["directory"], 0, CUTOFF,
                      starts["minifat"], plan[-2][1], END, 0)
        + struct.pack("<109I", *difat)
    )

    body = ministream.ljust(nsect(len(ministream)) * SECTOR, b"\0")
    for _, data in large:
        body += data.ljust(nsect(len(data)) * SECTOR, b"\0")
    mf = struct.pack(f"<{len(minifat)}I", *minifat) if minifat else b""
    body += mf.ljust(nsect(len(mf)) * SECTOR, b"\xff")
    body += directory
    body += struct.pack(f"<{len(fat)}I", *fat)
    return header + body


def main() -> None:
    src = ROOT / "src"
    js = (src / "octavio.js").read_bytes()
    rtf = (src / "instructions.rtf").read_bytes()
    streams = [
        ("DriverManifest", manifest(len(js), len(rtf))),
        ("ConfigSettings.xml", (src / "ConfigSettings.xml").read_bytes()),
        ("SystemFunctions.xml", (src / "SystemFunctions.xml").read_bytes()),
        ("SystemVariables.xml", (src / "SystemVariables.xml").read_bytes()),
        ("SystemEvents.xml", (src / "SystemEvents.xml").read_bytes()),
        ("instructions.rtf", zlib.compress(rtf, 9)),
        ("octavio.js", zlib.compress(js, 9)),
    ]
    out = ROOT / "dist" / "octavio.rtidriver"
    out.parent.mkdir(exist_ok=True)
    out.write_bytes(write_cfb(streams))
    print(out.relative_to(ROOT), out.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
