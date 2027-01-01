#!/usr/bin/env python3
"""Offline release checks. Optionally inspect the contents of a built Debian package."""
import argparse
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('package', type=Path, nargs='?')
parser.add_argument('--sdk', type=Path, help='iPhoneOS9.3.sdk for LIEF import verification')
args = parser.parse_args()
if args.sdk and not args.package:
    parser.error('--sdk requires the package path')


def require(ok, label):
    if not ok:
        raise SystemExit('FAIL ' + label)


control = dict(line.split(': ', 1) for line in (root/'control').read_text().splitlines() if ': ' in line)
version = control['Version']
require(control['Package'] == 'app.torrentfeed' and control['Architecture'] == 'iphoneos-arm', 'control')
require(re.fullmatch(r'\d+\.\d+\.\d+', version), 'version')
require('TorrentFeed/' + version + ' ' in (root/'App/AFClient.m').read_text(), 'user agent')
require('TorrentFeed ' + version + ' is' in (root/'README.md').read_text(), 'README version')


def bundle(folder):
    info = plistlib.loads((folder/'Info.plist').read_bytes())
    for key, expected in dict(CFBundleIdentifier='app.torrentfeed', CFBundleExecutable='TorrentFeed',
                              CFBundleShortVersionString=version, CFBundleVersion=version,
                              MinimumOSVersion='9.0', UIDeviceFamily=[2]).items():
        require(info.get(key) == expected, key)
    types = {t for entry in info['CFBundleDocumentTypes'] for t in entry['LSItemContentTypes']}
    require({'public.json','org.matroska.srt','org.w3.webvtt'} <= types, 'document types')
    for file in (root/'Res').iterdir():
        if file.is_file() and file.name != 'Info.plist':
            require((folder/file.name).read_bytes() == file.read_bytes(), file.name)


bundle(root/'Res')
subprocess.run([sys.executable, root/'Tests/localization.py'], check=True)
print('Source metadata PASS', version, flush=True)
if not args.package:
    sys.exit()
with tempfile.TemporaryDirectory() as tmp:
    for field in ['Package', 'Architecture', 'Version']:
        actual = subprocess.check_output(['dpkg-deb', '-f', args.package, field], text=True).strip()
        require(actual == control[field], field)
    subprocess.run(['dpkg-deb', '-x', args.package, tmp], check=True)
    app = Path(tmp)/'Applications/TorrentFeed.app'
    bundle(app)
    binary = app/'TorrentFeed'
    data = binary.read_bytes()
    magic, cpu, subtype, kind, count = struct.unpack_from('<5I', data)
    require((magic, cpu, subtype & 0xffffff, kind) == (0xfeedface, 12, 9, 2), 'armv7 executable')
    offset = 28
    commands = {}
    for i in range(count):
        cmd, size = struct.unpack_from('<2I', data, offset)
        require(size >= 8 and offset+size <= len(data), 'load command')
        commands[cmd] = struct.unpack_from('<I', data, offset+8)[0]
        offset += size
    require(commands.get(0x25) == 0x90000, 'iOS 9 deployment target')
    require(commands.get(0x1d), 'code signature command')
    print('Debian package, bundled resources and armv7 deployment target PASS', flush=True)
    if args.sdk:
        require((args.sdk/'usr/lib/libc++.tbd').exists(), 'iOS 9.3 C++ stubs')
        subprocess.run([sys.executable, root/'tools/check_imports.py', binary, args.sdk], check=True)
