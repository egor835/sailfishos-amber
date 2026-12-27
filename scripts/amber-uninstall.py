#!/usr/bin/python3
"""Android 13 PendingIntent fix for WayDroidService.removeApp on Amber07."""
import hashlib
import io
import os
from pathlib import Path
import struct
import subprocess
import sys
import zipfile
import zlib

JAR = "system/framework/org.lineageos.platform.jar"
ORIGINAL = "a45e4836805df5d11530f1f424565a86a0540a88989d00a8c3ab327b7ec21af2"


def patch(raw):
    if hashlib.sha256(raw).hexdigest() != ORIGINAL:
        raise SystemExit("Unsupported org.lineageos.platform.jar; no changes made")
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        dex = bytearray(archive.read("classes.dex"))
        directory = archive.start_dir
    # VANILLA 20260927: use FLAG_UPDATE_CURRENT | FLAG_IMMUTABLE for
    # getBroadcast(), exactly as in the adjacent installApp method.
    if dex[0x366c6:0x366d0] != bytes.fromhex("1504 0008 7140 4600 3241"):
        raise SystemExit("Unexpected PendingIntent.getBroadcast call")
    dex[0x366c9] = 0x0c
    dex[12:32] = hashlib.sha1(dex[32:]).digest()
    struct.pack_into("<I", dex, 8, zlib.adler32(dex[12:]))
    result = bytearray(raw)
    result[44:44 + len(dex)] = dex
    for offset in (14, directory + 16):
        struct.pack_into("<I", result, offset, zlib.crc32(dex))
    with zipfile.ZipFile(io.BytesIO(result)) as archive:
        if archive.testzip() or archive.read("classes.dex") != dex:
            raise ValueError("Invalid patched archive")
    return result


if __name__ == "__main__":
    if os.getuid() or sys.argv[1:] not in (["install"], ["remove"]):
        raise SystemExit("Run as root: amber-uninstall.py install|remove")
    base = Path("/var/lib/waydroid")
    state = subprocess.check_output(["lxc-info", "-P", str(base / "lxc"), "-n", "waydroid", "-sH"])
    if state.strip() != b"STOPPED":
        raise SystemExit("Stop Waydroid first")
    dest = base / "overlay" / JAR
    fixed = patch(subprocess.check_output(["debugfs", "-R", "cat /" + JAR,
                                           str(base / "images/system.img")]))
    if dest.is_symlink() or (dest.exists() and dest.read_bytes() != fixed):
        raise SystemExit("Check existing overlay: " + str(dest))
    if sys.argv[1] == "remove":
        dest.unlink(missing_ok=True)
    elif not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_suffix(".amber-new")
        with tmp.open("xb") as out:
            out.write(fixed)
        tmp.chmod(0o644)
        tmp.replace(dest)
