#!/usr/bin/env python3
"""Build Amber recovery packages; Amber07 uses the TWRP shell and ZIP API."""
import gzip
import hashlib
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import zipfile

src = Path(__file__).resolve().parent
sf = src.parent
android = sf / 'android'
images = sf / 'images'
cache = sf / 'recovery-cache'
build = sys.argv[1] if __name__ == '__main__' and len(sys.argv) > 1 else 'amber05'
version = {'amber05': '5.1.0.11', 'amber06': '5.2.0.23', 'amber07': '5.2.0.23'}[build]
release = sf.parent / 'release' / f'sailfish-{build}'
release.mkdir(parents=True, exist_ok=True)
keys = android / 'build/make/target/product/security'
host = android / 'out/host/linux-x86'
mic = android / f'SailfishOScommunity-release-{version}-amber-{build}'
rootfs = mic / f'sfe-amber-{version}-{build}.tar.bz2'
system = sf.parent / 'los18img/system.img'
vendor = sf.parent / 'los18img/vendor-amber-radio.img'
once = images / 'amber05-a11-once.img'
rd = images / f'{build}-initrd.gz'
name = f'SailfishOS-{version}-Amber-{build[-2:]}-recovery.zip'


def digest(path, expected=None, compressed=False):
    h = hashlib.sha256()
    with (gzip.open if compressed else open)(path, 'rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    if expected and h.hexdigest() != expected:
        raise ValueError(f'Unexpected SHA-256: {path}')
    return h.hexdigest()


def run(*args, **kw):
    subprocess.run(args, check=True, **kw)


def build_boot(tmp):
    # Keep the header and command line from the successful hardware test.
    template = once
    if build == 'amber07':
        template = images / 'amber07-boot.img'
    else:
        digest(once, 'f33b37d07aa3f43dd99d90fccbf47170f578ad4cd22a516643ef4599525b46a9')
    args = shlex.split(subprocess.check_output(
        ['unpack_bootimg', '--boot_img', template, '--out', tmp, '--format=mkbootimg'], text=True))
    if build == 'amber07':
        cmd = args.index('--cmdline') + 1
        if 'hybris_initramfs' not in args[cmd].split():
            raise ValueError('Missing initramfs flag')
        args[cmd] += ' buildvariant=userdebug veritykeyid=id:7e4333f9bba00adfe0ede979e28ed1920492b40f'
        if digest(tmp / 'kernel') != digest(sf / 'kernel-amber07/arch/arm64/boot/Image.gz-dtb'):
            raise ValueError('Wrong kernel')
    if build == 'amber06':
        kernel = sf / 'kernel-amber06/arch/arm64/boot/Image.gz-dtb'
        digest(kernel, '49a4f73901f3442dec92961d12d14a9dd62f267c6f965e2d30282e7a3f84af76')
        args[args.index('--kernel') + 1] = str(kernel)
    if build != 'amber07':
        digest(rd, '5d1cc38fe5be4206381c884f9ed54a6fbbd6c2bc9088d05a6a6550c055a2482a')
    ram = tmp / 'rd'
    ram.mkdir()
    run('bsdtar', 'xf', rd, '-C', ram)
    init = (ram / 'init').read_text()
    if 'DEFAULT_OS=sailfishos\n' not in init or 'restore_android' in init:
        raise ValueError('Not a production ramdisk')
    # Retain Hybris device discovery, remove both interactive debug sessions.
    common = init[:init.index('set_welcome_msg(){')]
    common += init[init.index('# enable using usb_setup'):init.index('inject_loop()')]
    common = common.replace('set -x\n', '')
    early = common + init[init.index('check_kernel_config() {'):init.index('# Now either initrd')]
    early += init[init.index('    /bin/busybox --install -s'):init.index('    # No target debug')]
    early += '''
    echo "" > /proc/sys/kernel/hotplug
    test -x /target/init-debug || reboot -f
    exec switch_root /target /init-debug
'''
    (ram / 'init').write_text(early)
    # Use the same configfs layout as the working test, without telnet or DHCP.
    late = common + init[init.index('usb_setup_configfs() {'):init.index('# This sets up the USB with whatever USB_FUNCTIONS are set to via android_usb')]
    late += '''
do_mount_devprocsys
CUSTOMPRODUCT=Phone
usb_setup_configfs "$(get_opt androidboot.serialno | head -1)"
rm -f /dev/block
mkdir -p /var/lib/amber-data || reboot -f
chown 1000:1000 /var/lib/amber-data || reboot -f
chmod 0771 /var/lib/amber-data || reboot -f
mount --bind /var/lib/amber-data /data || reboot -f
exec /sbin/preinit
'''
    (tmp / 'init-release').write_text(late)
    for path in (ram / 'init', tmp / 'init-release'):
        run('sh', '-n', path)
    with (tmp / 'ramdisk').open('wb') as out:
        run('bash', '-eo', 'pipefail', '-c',
            'find . -print0 | sort -z | cpio --null -o -H newc --owner=0:0 | gzip -9n',
            cwd=ram, stdout=out)
    run('mkbootimg', *args, '--output', tmp / 'unsigned.img')
    signer = sf / 'scripts/boot-signer.sh'
    boot = tmp / 'boot.img'
    run('bash', signer, '/boot', tmp / 'unsigned.img', keys / 'verity.pk8',
        keys / 'verity.x509.pem', boot)
    run('bash', signer, '-verify', boot, '-certificate', keys / 'verity.x509.pem')
    if boot.stat().st_size >= 67108864:
        raise ValueError('boot_a overflow')
    with boot.open('ab') as f:
        f.truncate(67108864)


def adaptation(tmp):
    tree = tmp / 'adaptation'
    tree.mkdir()
    modules, = (android / 'droid-local-repo/amber').glob('droid-hal-amber-kernel-modules-[0-9]*.aarch64.rpm')
    run('bsdtar', 'xf', modules, '-C', tree, './lib/modules')
    stage = sf / 'kernel-amber07/stage/lib/modules'
    files = list(stage.glob('*/kernel/**/*.ko'))
    if len(files) != 9:
        raise ValueError('Missing signed modules')
    for path in files:
        digest(tree / 'lib/modules' / path.relative_to(stage).parts[0] / path.name, digest(path))
    run('depmod', '-b', tree, '4.4.205-lineageos+')
    sensor = Path('usr/lib/systemd/system/sensorfwd.service.d/50-amber.conf')
    run('install', '-Dm644', android / 'hybris/droid-configs/sparse' / sensor, tree / sensor)
    run('tar', '--owner=0', '--group=0', '-cf', tmp / 'adaptation.tar', '-C', tree, 'lib', 'usr')


def package(tmp, mode='install'):
    name = (f'SailfishOS-{version}-Amber-07-TWRP-{mode}.zip' if build == 'amber07'
            else f'SailfishOS-{version}-Amber-{build[-2:]}-recovery.zip')
    hashes = {
        'BOOT': digest(tmp / 'boot.img'),
        'INIT': digest(tmp / 'init-release'),
        'MODE': mode,
        'SYSTEM': 'c25920b42051b142a62fc7b2fedcbaa93a1fcec46b365ffa1ab4ef42767704fc',
        'VENDOR': 'eeefe91bc1c742b8747fdda00027f8ddf48ab504a724abd14d4b0b477c51ed8f',
    }
    if mode == 'install':
        hashes['ROOTFS'] = digest(rootfs, '13bc6913e29b345ea23498ff71f6519a5b48ebf520dc9388060757cc506d497a'
                                  if build == 'amber05' else os.environ.get(build.upper() + '_ROOTFS_SHA256'))
    if mode == 'update':
        hashes['ADAPTATION'] = digest(tmp / 'adaptation.tar')
        if hashes['INIT'] != '2ad22734557ac16d9ef5765e551e1c99c0a23df4144d44af70322a833605ee65':
            raise ValueError('Amber06 init mismatch')
    cache.mkdir(exist_ok=True)
    with zipfile.ZipFile(tmp / 'input.zip', 'w', allowZip64=False) as z:
        binary = src / ('twrp-binary' if build == 'amber07' else 'update-binary')
        entry = zipfile.ZipInfo.from_file(binary, 'META-INF/com/google/android/update-binary')
        entry.external_attr = 0o100755 << 16
        z.writestr(entry, binary.read_text().replace('5.1.0.11', version).replace('@MODE@', mode))
        z.writestr('META-INF/com/google/android/updater-script', '# Handled by update-binary\n')
        z.write(src / 'install.sh', 'install.sh')
        z.write(tmp / 'rd/bin/busybox', 'busybox')
        z.write(tmp / 'init-release', 'init-release')
        if mode != 'rollback':
            z.write(tmp / 'boot.img', 'boot.img', zipfile.ZIP_DEFLATED)
        if mode != 'install':
            z.write(src / 'upgrade.sh', 'upgrade.sh')
        if mode == 'update':
            z.write(tmp / 'adaptation.tar', 'adaptation.tar', zipfile.ZIP_DEFLATED)
        z.writestr('hashes', ''.join(f'{k}={v}\n' for k, v in hashes.items()))
        if mode == 'install':
            z.write(rootfs, 'rootfs.tar.bz2')
        for part, image in ([('system', system), ('vendor', vendor)] if mode == 'install' else []):
            gz = cache / (image.name + '.gz')
            if not gz.exists():
                with gz.open('wb') as out:
                    run('gzip', '-6nc', image, stdout=out)
            digest(gz, hashes[part.upper()], compressed=True)
            z.write(gz, part + '.img.gz')
    run(android / 'prebuilts/jdk/jdk11/linux-x86/bin/java', '-Xmx4g',
        f'-Djava.library.path={host}/lib64', '-jar', host / 'framework/signapk.jar',
        '-w', keys / 'testkey.x509.pem', keys / 'testkey.pk8', tmp / 'input.zip', tmp / name)
    with zipfile.ZipFile(tmp / name) as z:
        bad = z.testzip()
        if bad:
            raise ValueError(f'CRC failure: {bad}')
    checksum = digest(tmp / name)
    os.replace(tmp / name, release / name)
    print(checksum, release / name)
    return f'{checksum}  {name}\n'


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(dir=cache.parent) as tmp:
        tmp = Path(tmp)
        build_boot(tmp)
        modes = ['install']
        if build == 'amber07':
            adaptation(tmp)
            modes = ['update', 'rollback', 'install']
        (release / 'SHA256SUMS').write_text(''.join(package(tmp, m) for m in modes))
