#!/usr/bin/env python3
"""Package a signed .app bundle into an .ipa with correct Unix permissions.

LiveContainer (and other on-device installers) extract .ipa archives with
libarchive using ARCHIVE_EXTRACT_PERM, so the permissions stored in the zip
entries are the permissions on disk. A plain `zip`/Xcode archive on macOS can
end up storing 0644 for every entry, which leaves guest main executables and
embedded dylibs non-executable.

This script:
  * assigns 0755 to every directory and every Mach-O file (main executable,
    embedded dylibs/frameworks), and 0644 to all other regular files;
  * writes Unix mode bits into each zip entry's external attributes
    (create_system = 3 / Unix);
  * verifies the resulting archive's entry modes.
"""

from __future__ import annotations

import os
import stat
import struct
import sys
import time
import zipfile
from pathlib import Path

MACHO_MAGICS = {
    0xFEEDFACE,  # MH_MAGIC (32-bit, big endian)
    0xCEFAEDFE,  # MH_CIGAM
    0xFEEDFACF,  # MH_MAGIC_64
    0xCFFAEDFE,  # MH_CIGAM_64
    0xCAFEBABE,  # FAT_MAGIC
    0xBEBAFECA,  # FAT_CIGAM
    0xCAFEBABF,  # FAT_MAGIC_64
    0xBFBAFECA,  # FAT_CIGAM_64
}


def is_macho(path: Path) -> bool:
    try:
        with path.open("rb") as f:
            head = f.read(8)
    except OSError:
        return False
    if len(head) < 4:
        return False
    for endian in (">", "<"):
        magic = struct.unpack(endian + "I", head[:4])[0]
        if magic in MACHO_MAGICS:
            return True
    return False


def wanted_mode(path: Path) -> int:
    if path.is_dir():
        return 0o755
    if is_macho(path):
        return 0o755
    return 0o644


def apply_modes(app: Path) -> None:
    """Set on-disk modes to match what we store in the archive."""
    for root, dirs, files in os.walk(app):
        root_path = Path(root)
        os.chmod(root_path, 0o755)
        for name in dirs:
            os.chmod(root_path / name, 0o755)
        for name in files:
            p = root_path / name
            if p.is_symlink():
                continue
            os.chmod(p, wanted_mode(p))


def add_entry(zf: zipfile.ZipFile, arcname: str, src: Path, mode: int, is_dir: bool) -> None:
    st = src.lstat()
    mtime = time.localtime(st.st_mtime)
    date_time = (
        max(1980, mtime.tm_year),
        mtime.tm_mon,
        mtime.tm_mday,
        mtime.tm_hour,
        mtime.tm_min,
        mtime.tm_sec & ~1,
    )
    if is_dir and not arcname.endswith("/"):
        arcname += "/"
    zi = zipfile.ZipInfo(arcname, date_time=date_time)
    zi.create_system = 3  # Unix
    zi.compress_type = zipfile.ZIP_STORED if is_dir else zipfile.ZIP_DEFLATED
    unix_mode = (stat.S_IFDIR if is_dir else stat.S_IFREG) | mode
    external = unix_mode << 16
    if is_dir:
        external |= 0x10  # MS-DOS directory attribute
    zi.external_attr = external
    if is_dir:
        zf.writestr(zi, b"")
    else:
        with src.open("rb") as f:
            zf.writestr(zi, f.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <path/to/App.app> <output.ipa>", file=sys.stderr)
        return 2
    app = Path(sys.argv[1]).resolve()
    out = Path(sys.argv[2]).resolve()
    if not app.is_dir() or app.suffix != ".app":
        print(f"error: not an .app bundle: {app}", file=sys.stderr)
        return 1

    apply_modes(app)
    out.parent.mkdir(parents=True, exist_ok=True)
    if out.exists():
        out.unlink()

    payload_dir = app.parent

    expected_modes: dict[str, int] = {}
    with zipfile.ZipFile(out, "w", allowZip64=True) as zf:
        add_entry(zf, "Payload", payload_dir, 0o755, True)
        expected_modes["Payload/"] = 0o755
        app_arc = f"Payload/{app.name}"
        add_entry(zf, app_arc, app, 0o755, True)
        expected_modes[app_arc + "/"] = 0o755
        for root, dirs, files in os.walk(app):
            root_path = Path(root)
            dirs.sort()
            files.sort()
            rel_root = root_path.relative_to(payload_dir)
            for name in dirs:
                p = root_path / name
                arc = "Payload/" + str(rel_root / name)
                add_entry(zf, arc, p, 0o755, True)
                expected_modes[arc + "/"] = 0o755
            for name in files:
                p = root_path / name
                rel = rel_root / name
                arcname = "Payload/" + str(rel)
                if p.is_symlink():
                    zi = zipfile.ZipInfo(arcname)
                    zi.create_system = 3
                    zi.external_attr = (stat.S_IFLNK | 0o777) << 16
                    zf.writestr(zi, os.readlink(p))
                    expected_modes[arcname] = 0o777
                else:
                    mode = wanted_mode(p)
                    add_entry(zf, arcname, p, mode, False)
                    expected_modes[arcname] = mode

    # Verify every entry's Unix mode.
    errors = []
    with zipfile.ZipFile(out) as zf:
        names = set()
        for zi in zf.infolist():
            names.add(zi.filename)
            mode = (zi.external_attr >> 16) & 0o7777
            expected = expected_modes.get(zi.filename)
            if expected is not None and mode != expected:
                errors.append(f"{zi.filename}: mode {oct(mode)}, expected {oct(expected)}")
        for name in expected_modes:
            if name not in names:
                errors.append(f"missing entry: {name}")
    if errors:
        for e in errors[:20]:
            print("mode check failed:", e, file=sys.stderr)
        return 1

    total = sum(zi.file_size for zi in zipfile.ZipFile(out).infolist())
    print(f"wrote {out} ({out.stat().st_size:,} bytes, {total:,} uncompressed)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
