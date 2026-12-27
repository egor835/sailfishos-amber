#!/usr/bin/python3
"""Guard NetworkStatsService.removeUidsLocked on Amber's Android 13 build."""
import hashlib
import io
import os
from pathlib import Path
import struct
import subprocess
import zipfile
import zlib

JAR = "system/apex/com.android.tethering/javalib/service-connectivity.jar"
ORIGINAL = "4cdd8de6c8508672ee6c3940e08ee136706b657956ba40a47f8c141b8214f09f"


def patch(raw):
    if hashlib.sha256(raw).hexdigest() != ORIGINAL:
        raise SystemExit("Unsupported service-connectivity.jar; no changes made")
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        dex = bytearray(archive.read("classes.dex"))
        directory = archive.start_dir
    # Exact DEX layout from VANILLA 20260927. Keep code size, register
    # count, branch targets after the guard and method references intact.
    start = 0x144A60
    old = dex[start:start + 2 * 0x39]
    if old[0x32 * 2:0x35 * 2] != bytes.fromhex("7020 943b 2300"):
        raise SystemExit("Unexpected deleteKernelTagData call")
    # Replace the verbose StringBuilder log with two Log.v calls. This
    # frees space for a null check without changing DEX section offsets.
    body = bytes.fromhex("""
        6300 4b16 3800 1800
        1a01 af1c 1a00 b73f 7120 0d16 0100
        7110 733e 0400 0c00 7120 0d16 0100
    """).ljust(2 * 0x1a, b"\0")
    # Always poll and clear both Android recorders. Only the kernel loop
    # needs mCookieTagMap, which is null when BPF stats are unavailable.
    body += old[2 * 0x1e:2 * 0x2c]
    body += bytes.fromhex("5430 6c16 3800 0e00")  # if (mCookieTagMap == null) return
    if len(body) != 2 * 0x2c:
        raise ValueError("Invalid code size")
    dex[start:start + len(body)] = body
    dex[12:32] = hashlib.sha1(dex[32:]).digest()
    struct.pack_into("<I", dex, 8, zlib.adler32(dex[12:]))
    # classes.dex is the first uncompressed, aligned ZIP entry.
    result = bytearray(raw)
    result[44:44 + len(dex)] = dex
    for offset in (14, directory + 16):
        struct.pack_into("<I", result, offset, zlib.crc32(dex))
    with zipfile.ZipFile(io.BytesIO(result)) as archive:
        if archive.testzip() or archive.read("classes.dex") != dex:
            raise ValueError("Invalid patched archive")
    return result


if __name__ == "__main__":
    base = Path("/var/lib/waydroid")
    if os.getuid() or not os.uname().release.startswith("4.4.205-"):
        raise SystemExit("Run as root on Amber07")
    state = subprocess.check_output(["lxc-info", "-P", str(base / "lxc"), "-n", "waydroid", "-sH"])
    if state.strip() != b"STOPPED":
        raise SystemExit("Stop Waydroid first")
    raw = subprocess.check_output(["debugfs", "-R", "cat /" + JAR, str(base / "images/system.img")])
    fixed = patch(raw)
    dest = base / "overlay" / JAR
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        if dest.read_bytes() != fixed:
            raise SystemExit("Existing overlay differs; check " + str(dest))
    else:
        with dest.open("xb") as out:
            out.write(fixed)
        dest.chmod(0o644)
    print("NetworkStats overlay:", dest)
