#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Build the desktop palette on Apple silicon. No install, input registration or permission changes."""

import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
SRC = Path('Sources')
NAME = 'ErhaiTouchKeyboard'
IDENTIFIER = 'org.erhai.inputmethod.touchkeyboard'
VERSION = '0.16.0'
RIGHTS = {'com.apple.developer.hid.virtual.device': True}
FRAMEWORKS = ['-framework', 'AppKit', '-framework', 'Carbon', '-framework', 'InputMethodKit']


def run(*args):
    subprocess.run(args, check=True)


def output(*args):
    return subprocess.check_output(args)


def compile_keyboard(work, binary, tests=False):
    target = ('arm64' if tests else 'arm64e') + '-apple-macos26.0'
    clang = ['xcrun', 'clang', '-target', target, '-fobjc-arc', '-fblocks', '-O2',
             '-Wall', '-Wextra', '-Werror', f'-DTOUCH_KEYBOARD_PRODUCT="{NAME}"']
    swift = ['xcrun', 'swiftc', '-whole-module-optimization', '-warnings-as-errors',
             '-target', target, '-parse-as-library', '-module-name', NAME,
             '-import-objc-header', SRC / 'Bridge.h', *FRAMEWORKS]
    sources = sorted(SRC.rglob('*.swift'))
    if tests:
        clang.append('-DERHAI_SIMULATED=1')
        swift += ['-DERHAI_SIMULATED', '-DERHAI_HEADLESS', '-Xcc', '-DERHAI_SIMULATED=1']
        sources += sorted(Path('Tests').glob('*.swift'))
    else:
        # ld-classic emits the same arm64e ABI (USR00) as the original tablet executable.
        linker = output('xcrun', '--find', 'ld-classic').decode().strip()
        swift += ['-O', '-use-ld=' + linker, '-framework', 'IOKit']
    objects = []
    for source in (SRC / 'HID/OPDTouchBridge.m', SRC / 'GlassFocus.m'):
        obj = work / (source.stem + '.o')
        run(*clang, '-c', source, '-o', obj)
        objects.append(obj)
    run(*swift, *sources, *objects, '-o', binary)


def test(work):
    sanitizer = ['-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-Wall', '-Wextra', '-Werror']
    run('xcrun', 'clang++', '-std=c++17', *sanitizer, 'Tests/osk_policy.cpp', '-o', work / 'policy')
    run(work / 'policy')
    run('xcrun', 'clang', '-fblocks', '-fobjc-arc', '-DERHAI_SIMULATED=1', *sanitizer,
        'Tests/glass_focus.m', *FRAMEWORKS, '-framework', 'Foundation', '-o', work / 'focus')
    run(work / 'focus')
    binary = work / 'panels'
    compile_keyboard(work, binary, tests=True)
    imports = output('xcrun', 'nm', '-u', binary).decode()
    for symbol in ('_IOHIDUserDevice', '_IOHIDManager', '_CGEventPost', '_CGRequestPostEventAccess',
                   '_OBJC_CLASS_$_IMKServer'):
        if symbol in imports:
            raise ValueError(f'Unexpected device or output API in test executable: {symbol}')
    renders = ROOT / '.build/renders'
    renders.mkdir(exist_ok=True)
    run(binary, renders)


def metadata():
    return dict(CFBundleDevelopmentRegion='en', CFBundleDisplayName='On-Screen Keyboard',
                CFBundleExecutable=NAME, CFBundleIdentifier=IDENTIFIER, CFBundleName='On-Screen Keyboard',
                CFBundlePackageType='APPL', CFBundleShortVersionString=VERSION, CFBundleVersion=VERSION,
                LSMinimumSystemVersion='26.0', LSUIElement=True, InputMethodType='palette',
                ComponentInvisibleInSystemUI=True, InputMethodConnectionName=IDENTIFIER + '_Connection',
                InputMethodServerControllerClass='TouchKeyboardController',
                tsInputMethodCharacterRepertoireKey=['Latn'],
                NSHumanReadableCopyright='See Resources/Licenses for authors and licenses.')


def verify(app):
    run('/usr/bin/codesign', '--verify', '--strict', '--deep', '--all-architectures', app)
    rights = plistlib.loads(output('/usr/bin/codesign', '-d', '--entitlements', '-', '--xml', app))
    if rights != RIGHTS:
        raise ValueError(f'Unexpected entitlements: {rights}')
    if plistlib.loads((app / 'Contents/Info.plist').read_bytes()) != metadata():
        raise ValueError('Wrong InputMethodKit identity')
    binary = app / 'Contents/MacOS' / NAME
    data = binary.read_bytes()
    # mach-o/loader.h MH_MAGIC_64, mach/machine.h CPU_TYPE_ARM64 and SUBTYPE_ARM64E, MH_EXECUTE.
    if struct.unpack_from('<4I', data) != (0xfeedfacf, 0x100000c, 0x80000002, 2):
        raise ValueError('Expected the tablet arm64e USR00 executable')
    if b'/Users/' in data or b'/private/var/folders/' in data:
        raise ValueError('Local path in executable')
    imports = output('xcrun', 'nm', '-u', binary).decode()
    for symbol in ('_OBJC_CLASS_$_IMKServer', '_IOHIDUserDeviceActivate', '_IOHIDUserDeviceHandleReportWithTimeStamp'):
        if symbol not in imports:
            raise ValueError(f'Missing {symbol}')
    for symbol in ('_IOHIDManagerRegisterInputReportCallback', '_CGEventTapCreate', '_CGRequestPostEventAccess',
                   '_TISRegisterInputSource', '_TISDeselectInputSource', '_socket', '_bind', '_listen'):
        if any(line.split()[-1] == symbol for line in imports.splitlines() if line.strip()):
            raise ValueError(f'Unexpected import {symbol}')
    print('PASS signed arm64e USR00 palette, stock IMK identity and HID-only entitlement')


def release(work):
    app = work / (NAME + '.app')
    contents = app / 'Contents'
    resources = contents / 'Resources'
    executable = contents / 'MacOS' / NAME
    executable.parent.mkdir(parents=True)
    compile_keyboard(work, executable)
    (contents / 'Info.plist').write_bytes(plistlib.dumps(metadata()))
    for lang, title in [('en', 'On-Screen Keyboard'), ('zh-Hans', '屏幕键盘')]:
        p = resources / (lang + '.lproj') / 'InfoPlist.strings'
        p.parent.mkdir(parents=True)
        p.write_bytes(plistlib.dumps(dict(CFBundleName=title, CFBundleDisplayName=title)))
    for p in ('LICENSE', 'NOTICE', 'Mini/LICENSE', 'Mini/NOTICE', 'Mini/THIRD_PARTY_NOTICES.md', 'OnePlusPad/LICENSE'):
        dest = resources / 'Licenses' / p
        dest.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(Path(p) if '/' not in p else Path('Licenses') / p, dest)
    entitlements = work / 'hid.plist'
    entitlements.write_bytes(plistlib.dumps(RIGHTS))
    run(os.environ.get('RCODESIGN', 'rcodesign'), 'sign', '--config-file', '/dev/null', '--timestamp-url',
        'none', '--entitlements-xml-file', entitlements, app)
    verify(app)
    dest = ROOT / 'dist'
    dest.mkdir(exist_ok=True)
    path = dest / f'{NAME}-{VERSION}.zip'
    with zipfile.ZipFile(work / path.name, 'w', compression=zipfile.ZIP_DEFLATED) as z:
        for f in sorted(app.rglob('*')):
            if f.is_symlink():
                raise ValueError(f)
            if f.is_file():
                info = zipfile.ZipInfo(f.relative_to(work).as_posix())
                info.external_attr = (0o100755 if f == executable else 0o100644) << 16
                z.writestr(info, f.read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    digest = hashlib.sha256((work / path.name).read_bytes()).hexdigest()
    (work / path.name).replace(path)
    (dest / 'SHA256SUMS').write_text(f'{digest}  {path.name}\n')
    print(digest, path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('test', 'release', 'verify'))
    parser.add_argument('--app', type=Path, help='The unpacked .app to check')
    args = parser.parse_args()
    if args.action == 'verify':
        if not args.app:
            parser.error('verify needs --app')
        verify(args.app.resolve())
        return
    os.chdir(ROOT)
    build = ROOT / '.build'
    build.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as scratch:
        (test if args.action == 'test' else release)(Path(scratch))


if __name__ == '__main__':
    main()
