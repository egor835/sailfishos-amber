#!/usr/bin/python3 -I
"""Disable TCP segmentation offload on Waydroid's veth before Android starts."""
import ctypes
import fcntl
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys

hook = Path('/usr/local/sbin/amber-tso')
config = Path('/var/lib/waydroid/lxc/waydroid/config')
setting = f'lxc.hook.start-host = {hook}'


def ethtool(sock, command):
    value = ctypes.create_string_buffer(struct.pack('II', command, 0))
    request = struct.pack('16sP16x', b'eth0', ctypes.addressof(value))
    fcntl.ioctl(sock, 0x8946, request)  # SIOCETHTOOL
    return struct.unpack_from('II', value.raw)[1]


def disable(pid):
    # LXC start-host runs in the host namespaces. Enter only the child's netns.
    ns = f'/proc/{int(pid)}/ns/net'
    if os.path.samefile(ns, '/proc/self/ns/net'):
        raise SystemExit('Refusing to change the host network')
    with open(ns, 'rb') as fd:
        if ctypes.CDLL(None, use_errno=True).setns(fd.fileno(), 0x40000000):
            raise OSError(ctypes.get_errno(), 'setns(CLONE_NEWNET)')
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        # Linux 4.4 ETHTOOL_STSO covers TCPv4, TCPv6 and ECN.
        ethtool(sock, 0x1f)
        if ethtool(sock, 0x1e):
            raise SystemExit('TSO still active on Waydroid eth0')


def install(remove):
    state = subprocess.check_output(['lxc-info', '-P', str(config.parent.parent),
                                     '-n', 'waydroid', '-sH'])
    if state.strip() != b'STOPPED':
        raise SystemExit('Stop Waydroid first')
    text = config.read_text()
    lines = text.splitlines()
    if remove:
        if setting in lines:
            config.write_text(''.join(line for line in text.splitlines(True)
                                      if line.strip() != setting))
            hook.unlink(missing_ok=True)
        return
    if 'lxc.net.0.type = veth' not in lines or 'lxc.net.0.name = eth0' not in lines:
        raise SystemExit('Unexpected Waydroid network configuration')
    source = Path(__file__).read_bytes()
    if hook.is_symlink() or (hook.exists() and hook.read_bytes() != source):
        raise SystemExit(f'Check existing {hook}')
    hook.parent.mkdir(parents=True, exist_ok=True)
    if not hook.exists():
        with hook.open('xb') as out:
            out.write(source)
    hook.chmod(0o755)
    if setting not in lines:
        config.write_text(text.rstrip('\n') + '\n' + setting + '\n')


if __name__ == '__main__':
    if os.geteuid():
        raise SystemExit('Run as root')
    if Path(__file__) == hook:
        disable(os.environ['LXC_PID'])
    elif sys.argv[1:] in (['install'], ['remove']):
        install(sys.argv[1] == 'remove')
    else:
        raise SystemExit('Usage: amber-tso.py install|remove')
