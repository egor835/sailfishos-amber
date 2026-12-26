"""Verify signapk -w CMS against the Android test certificate and check ZIP CRCs."""
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

cert = Path(__file__).resolve().parents[1]/'android/build/make/target/product/security/testkey.x509.pem'
with tempfile.TemporaryDirectory() as tmp:
    cms = Path(tmp)/'signature.der'
    for arg in sys.argv[1:]:
        with open(arg, 'rb') as f:
            size = f.seek(-6, 2) + 6
            footer = f.read()
            sig = int.from_bytes(footer[:2], 'little')
            comment = int.from_bytes(footer[4:], 'little')
            if footer[2:4] != b'\xff\xff' or not 6 < sig <= comment:
                raise ValueError('Missing signapk footer')
            f.seek(size-sig)
            cms.write_bytes(f.read(sig-6))
        with subprocess.Popen(['head', '-c', str(size-comment-2), arg], stdout=subprocess.PIPE) as stream:
            subprocess.run(['openssl', 'cms', '-verify', '-binary', '-inform', 'DER',
                            '-in', cms, '-content', '/dev/stdin', '-nointern', '-certfile',
                            cert, '-noverify', '-out', '/dev/null'], stdin=stream.stdout, check=True)
            if stream.wait():
                raise ValueError('Incomplete data')
        with zipfile.ZipFile(arg) as z:
            if bad := z.testzip():
                raise ValueError(bad)
        print(arg, 'OK')
