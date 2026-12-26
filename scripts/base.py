"""Recover the pinned Android base from an install ZIP, or patch a raw vendor."""
from pathlib import Path
import gzip
import hashlib
import shutil
import sys
import tempfile
import zipfile

base = Path(__file__).resolve().parents[2] / 'los18img'
base.mkdir(exist_ok=True)
expected = {
    'system.img': 'c25920b42051b142a62fc7b2fedcbaa93a1fcec46b365ffa1ab4ef42767704fc',
    'vendor-amber-radio.img': 'eeefe91bc1c742b8747fdda00027f8ddf48ab504a724abd14d4b0b477c51ed8f',
}


def verify(path, digest):
    with path.open('rb') as f:
        if hashlib.file_digest(f, 'sha256').hexdigest() != digest:
            raise SystemExit(f'Wrong Android base: {path}')


with tempfile.TemporaryDirectory(dir=base) as tmp:
    tmp = Path(tmp)
    if len(sys.argv) == 2:
        with zipfile.ZipFile(sys.argv[1]) as z:
            for name, entry in zip(expected, ['system.img.gz', 'vendor.img.gz']):
                with z.open(entry) as src, gzip.open(src) as stream, (tmp/name).open('wb') as out:
                    shutil.copyfileobj(stream, out, 1048576)
    elif len(sys.argv) == 1:
        raw = base/'vendor.img'
        verify(raw, '88163ba6dbc829fe72ebfe14214be465da1f81b516901cb42754f053360c04be')
        # This specific ext4 image has a contiguous manifest. Preserve its size and inode.
        data = bytearray(raw.read_bytes())
        pos = data.index(b'<name>android.hardware.radio.config</name>')
        start = data.rindex(b'    <hal format="hidl">', 0, pos)
        end = data.index(b'</hal>\n', pos) + len(b'</hal>\n')
        stop = data.index(b'</manifest>\n', end) + len(b'</manifest>\n')
        data[start:stop] = data[end:stop] + b' ' * (end-start)
        (tmp/'vendor-amber-radio.img').write_bytes(data)
    else:
        raise SystemExit('base.py [TWRP-install.zip]')
    for name, sha in expected.items():
        if (base/name).exists():
            verify(base/name, sha)
        if (tmp/name).exists():
            verify(tmp/name, sha)
        else:
            verify(base/name, sha)
    for path in tmp.iterdir():
        if not (base/path.name).exists():
            path.rename(base/path.name)
    print('Android base OK')
