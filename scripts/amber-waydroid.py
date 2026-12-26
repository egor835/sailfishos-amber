"""Apply Amber fixes as root after waydroid init, with the session stopped."""
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

base = Path('/var/lib/waydroid')
lxc = base / 'lxc/waydroid'
state = subprocess.check_output(['lxc-info', '-P', str(lxc.parent), '-n', 'waydroid', '-sH'])
if state.strip() != b'STOPPED':
    raise SystemExit('Stop Waydroid first')
if 'vendor_type = HALIUM_11' not in (base / 'waydroid.cfg').read_text():
    raise SystemExit('Expected HALIUM_11')

# Read the unmodified system image without mounting it over Waydroid.
def original(path):
    return subprocess.check_output(['debugfs', '-R', 'cat /' + path,
                                    str(base / 'images/system.img')])


def overlay(path, data):
    dest = base / 'overlay' / path
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists() and dest.read_bytes() != data:
        raise SystemExit(f'Check existing override: {dest}')
    dest.write_bytes(data)


# The host declares IVibrator but has no service. Use Waydroid's own HAL.
hosts = 'system/etc/hosthals.xml'
root = ET.fromstring(original(hosts))
for hal in root.findall('hal'):
    if hal.findtext('name') == 'android.hardware.vibrator':
        root.remove(hal)
overlay(hosts, ET.tostring(root))

config = lxc / 'config'
text = config.read_text()
# Android routes by UID and fwmark. Keep this setting in its netns only.
setting = 'lxc.sysctl.net.ipv4.conf.all.rp_filter = 0'
if setting not in text.splitlines():
    text += '\n' + setting + '\n'

# Only the old Amber06 kernel lacks isolated devpts.
if not Path('/dev/pts/ptmx').exists():
    init = 'system/etc/init/hw/init.rc'
    rc = original(init)
    marker = b'on early-init\n'
    if rc.count(marker) != 1:
        raise SystemExit('Unexpected Android init.rc')
    overlay(init, rc.replace(marker, marker + b'    mount devpts devpts /dev/pts gid=5,mode=600\n'))
    text = text.replace('lxc.pty.max = 10', 'lxc.pty.max = 0')
    nodes = lxc / 'config_nodes'
    nodes.write_text(nodes.read_text().replace('mode=644,ptmxmode=666', 'gid=5,mode=600'))
config.write_text(text.replace('lxc.hook.post-stop = /dev/null\n', ''))
