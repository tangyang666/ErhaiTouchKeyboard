#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Build a private RAM-only trial from a matching Pad build and a local keyboard ZIP.

Use a fresh output path outside both checkouts and the build. The keyboard
archive must match v0.16.0. This command does not install or contact a device.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import runpy
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import zipfile

from build import NAME, VERSION

ROOT = Path(__file__).resolve().parent
# The Pad boot bundle, trust gate, recipe and APFS tools must all come from the same revision.
PAD_REVISION = '03aee4990260644e69be3176de9745f4fc33c84d'
# ErhaiTouchKeyboard v0.16.0, built from 52441a42c9135e677ca96f94050cf51507e4d27b.
ZIP_BYTES = 505277
ZIP_SHA256 = '1f8e2ccd54dcdeca67901cbfb8c3870affc96e364105a70aaa329c26ddf5cb6a'
CDHASH = 'ecd15df64e7e0b402a817a597cdca12c5d21c9bc'
APP = f'opt/erhai/Applications/{NAME}.app/'
PROGRAM = 'Contents/MacOS/' + NAME
EXECUTABLE = '/image/Project/' + APP + PROGRAM
LICENSES = {'Contents/Resources/Licenses/' + p for p in (
    'LICENSE', 'NOTICE', 'Mini/LICENSE', 'Mini/NOTICE', 'Mini/THIRD_PARTY_NOTICES.md', 'OnePlusPad/LICENSE')}


class PadTools:
    """Use only the pinned commit, independent of the local branch and working files."""

    def __init__(self, repo, work):
        self.root = work / 'pad'
        tree = subprocess.run(
            ['git', '--no-replace-objects', '-C', repo, 'archive', '--format=tar', PAD_REVISION,
             'tools', 'pins', 'boards', 'image', 'boot/darwin', 'userland/osk'],
            env=dict(os.environ, GIT_NO_LAZY_FETCH='1'), capture_output=True)
        if tree.returncode:
            detail = tree.stderr.decode(errors='replace').strip()
            raise ValueError(f'Cannot read Pad revision {PAD_REVISION} from {repo}: {detail}')
        with tarfile.open(fileobj=io.BytesIO(tree.stdout)) as archive:
            archive.extractall(self.root, filter='data')

        sys.path.insert(0, str(self.root / 'tools/build-support'))
        import desktop
        import tablet
        import utilities
        import volumes
        import apfs_vm
        import trust_gate

        self.desktop, self.tablet, self.volumes = desktop, tablet, volumes
        self.vm, self.gate = apfs_vm, trust_gate
        self.hook = runpy.run_path(str(self.root / 'tools/boot-hook.py'))
        self.link = runpy.run_path(str(self.root / 'userland/osk/build.py'))['APP']
        self.stock = {p[len(self.link) + 1:] for p in utilities.REQUIRED_RELEASE if p.startswith(self.link + '/')}


def trial_recipe(pad, profile, keyboard, work):
    """Keep the Data link and Project mount list; stage only the replacement bundle."""
    original = tomllib.loads(profile.read_text())
    files = [f for f in original['file'] if f['volume'] == 'Project']
    paths = [f['path'] for f in files]
    old = {f['path'][len(APP):]: f for f in files if f['path'].startswith(APP)}
    links = [f.get('link') for f in original['file'] if f['volume'] == 'Data' and f['path'] == pad.link]
    if len(paths) != len(set(paths)) or old.keys() != pad.stock or links != ['/' + APP.rstrip('/')]:
        raise ValueError('Expected the stock Project palette and its Data link')
    info = 'Contents/Info.plist'
    stock = plistlib.loads(Path(old[info]['source']).read_bytes())
    # Bound the read even if the user supplied a disk image by mistake. Unpack exactly the bytes checked.
    with keyboard.open('rb') as stream:
        archive = stream.read(ZIP_BYTES + 1)
    if hashlib.sha256(archive).hexdigest() != ZIP_SHA256:
        raise ValueError(f'Wrong keyboard ZIP digest. Expected v{VERSION} SHA-256 {ZIP_SHA256}')
    prefix = Path(pad.link).name + '/'
    names = sorted(pad.stock | LICENSES)
    with zipfile.ZipFile(io.BytesIO(archive)) as package:
        if sorted(package.namelist()) != [prefix + p for p in names]:
            raise ValueError('Unexpected keyboard archive contents')
        new = plistlib.loads(package.read(prefix + info))
        keys = ('CFBundleIdentifier', 'CFBundleExecutable', 'InputMethodType', 'InputMethodConnectionName',
                'InputMethodServerControllerClass', 'ComponentInvisibleInSystemUI', 'LSUIElement')
        if new['CFBundleVersion'] != VERSION or any(new[k] != stock[k] for k in keys):
            raise ValueError('Keyboard version or input method identity mismatch')
        files = [f for f in files if not f['path'].startswith(APP)]
        for name in names:
            entry = package.getinfo(prefix + name)
            if not stat.S_ISREG(entry.external_attr >> 16):
                raise ValueError(f'Not a regular file: {name}')
            source = work / entry.filename
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(package.read(entry))
            files.append(dict(path=APP + name, source=str(source), volume='Project',
                              mode=0o755 if name == PROGRAM else 0o644))
    lines = ['project_mounts = ' + json.dumps(original['project_mounts'])]
    for item in files:
        lines.append('\n[[file]]')
        lines.extend(f'{json.dumps(k)} = {json.dumps(v, ensure_ascii=False)}' for k, v in item.items())
    recipe = work / 'project.toml'
    recipe.write_text('\n'.join(lines) + '\n')
    return recipe


def check_replacement(before, after):
    """The rescan may change one executable's CodeDirectory and nothing else."""
    def index(records):
        result = {(r['path'], r['cpu'], r['subtype']): r for r in records}
        if len(result) != len(records):
            raise ValueError('Duplicate Mach-O slice')
        return result

    expected = index(before)
    targets = [key for key in expected if key[0] == EXECUTABLE]
    if len(targets) != 1 or expected[targets[0]]['cdhash'] == CDHASH:
        raise ValueError('Expected one stock keyboard executable')
    key, = targets
    expected[key] = dict(expected[key], cdhash=CDHASH)
    if index(after) != expected:
        raise ValueError('Expected only the pinned keyboard to change in the inventory')


def assemble(pad, build, inputs, keyboard, work):
    trust_gate = pad.gate
    directory = build / 'desktop'
    volumes = directory / 'volumes'
    root, seed, project = (volumes / p for p in ('disk.img', 'scratch-disk.img', 'scratch-project.img'))
    profile, bundle = directory / 'desktop.toml', build / 'BOOT.BIN'
    stage, loader, manager = (build / p for p in ('stage0.bin', 'boot-esp-persistent.img', 'UniXNU.efi'))
    for path in (stage, loader, manager, root, seed, project, profile, bundle):
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f'Missing build input: {path}')
    inventory = json.loads((volumes / 'inventory.json').read_text())
    system = volumes / 'root-inventory.json'
    cached = json.loads(system.read_text())
    records = inventory['records']
    if not trust_gate.root_matches(cached, root) or cached['records'] != [
            r for r in records if not r['path'].startswith('/image/Project/')]:
        raise ValueError('Root inventory does not match the build')
    stamp = (directory / 'project-recipe.sha256').read_text().strip()
    if pad.desktop._recipe_volume_digests(profile)['Project'] != stamp:
        raise ValueError('Project sources changed since the build')
    apple = (volumes / 'apple.trustcache').read_bytes()
    fields = trust_gate.payload(bundle)
    with bundle.open('rb') as stream:
        header = bytearray(stream.read(pad.hook['BUNDLE_HEADER']))
    if (not trust_gate.gate(inventory, root, seed, [bundle], project)
            or fields[3] != trust_gate.make_trust(records, apple)
            or bundle.stat().st_size != pad.hook['BUNDLE_HEADER'] + sum(map(len, fields))):
        raise ValueError('BOOT.BIN does not match the build inventory')

    recipe = trial_recipe(pad, profile, keyboard, work)
    prebuilt = build / 'prebuilt-host-tools'
    if prebuilt.is_dir():
        os.environ['APFS_PREBUILT_DIR'] = str(prebuilt)
    lock = tomllib.loads((pad.root / 'pins/image-tools.lock.toml').read_text())
    for name in ('apfsprogs', 'linux-apfs-rw'):
        pin = lock[name]
        archive = inputs / (name + '-' + pin['commit'][:8] + '.tar.gz')
        if archive.is_file():
            os.environ[pin['archive_env']] = str(archive)
    os.environ['APFS_GUEST_ROOT'] = str(pad.volumes.prepare_guest(
        work, inputs, lock['guest'], need_headers=not prebuilt.is_dir()))
    tools = pad.vm.Tools(work)
    trial = pad.tablet.project_image(tools, recipe, work)
    scanned = trust_gate.scan(root, seed, work, trust_gate.prepare_scanner(work), root_inventory=system,
                              project_image=trial, tools=tools)
    if scanned['seed_sha256'] != inventory['seed_sha256'] or scanned['root_stat'] != inventory['root_stat']:
        raise ValueError('System disk or seed changed during assembly')
    check_replacement(records, scanned['records'])
    fields[2] = seed.read_bytes() + trial.read_bytes()
    fields[3] = trust_gate.make_trust(scanned['records'], apple)
    payload, image = work / 'BOOT.BIN', work / 'trial.img'
    # Update the sizes in struct boot_bundle (boot/darwin/Handoff.h), preserving the command verbatim.
    struct.pack_into('<4I', header, 0, *map(len, fields))
    payload.write_bytes(b''.join([header, *fields]))
    pad.hook['hook_boot_image'](no_android=True, stage0_path=stage, uefi_path=loader, bundle_path=payload,
                                manager_path=manager, output_path=image)
    if trust_gate.payload(image) != fields or not trust_gate.gate(scanned, root, seed, [image], trial):
        raise ValueError('RAM image failed the final inventory check')
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--upstream', type=Path, required=True, help=f'local Pad Git repository containing {PAD_REVISION}')
    parser.add_argument('--keyboard', type=Path, required=True, help=f'local {NAME}-{VERSION}.zip')
    parser.add_argument('--build', type=Path, required=True, help='matching tools/build output')
    parser.add_argument('--inputs', type=Path, required=True, help='tools/build input cache')
    parser.add_argument('--output', type=Path, required=True, help='new private RAM image')
    args = parser.parse_args()
    repo, build, inputs = args.upstream.resolve(), args.build.resolve(), args.inputs.resolve()
    output = args.output.absolute()
    if os.path.lexists(output) or any(output.resolve().is_relative_to(p) for p in (ROOT, repo, build, inputs)):
        parser.error('Choose a new output file outside both checkouts, build and input cache')
    if not args.keyboard.is_file():
        parser.error('Missing local keyboard ZIP')
    if not inputs.is_dir():
        parser.error('Missing inputs directory')
    try:
        with tempfile.TemporaryDirectory(dir=output.parent) as folder:
            work = Path(folder)
            pad = PadTools(repo, work)
            try:
                image = assemble(pad, build, inputs, args.keyboard, work)
            except pad.vm.Failed as error:
                parser.error(str(error))
            image.chmod(0o600)
            os.link(image, output)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, tarfile.TarError,
            zipfile.BadZipFile, struct.error) as error:
        parser.error(str(error))
    print(f'{output}: private RAM boot only. Do not flash or share.')


if __name__ == '__main__':
    main()
