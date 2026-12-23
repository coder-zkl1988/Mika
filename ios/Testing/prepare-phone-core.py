#!/usr/bin/env python3
"""Stage the pinned device-only Rust library for PhoneResearch, outside all app sources."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

IOS = Path(__file__).resolve().parents[1]
REVISION = '9e3c1e2ef990824d5272cf49e04a2ae84faefa9b'
NATIVE = Path('tooling/ios/phone-self-runner')
TARGET = 'aarch64-apple-ios'
EXPORTS = {'build_identity', 'start', 'start_bytes', 'request', 'cancel', 'stop'}


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def prepare(repo, archive, offline):
    native = repo / NATIVE
    if not (native / 'Cargo.lock').is_file():
        raise SystemExit('Provide the local dsh-Go checkout with --dsh-root.')
    # The ABI and attribution below were reviewed for this component revision.
    subprocess.run(['git', '-C', repo, 'diff', '--exit-code', '--quiet', REVISION, '--', NATIVE, 'LICENSE'], check=True)
    pins = json.loads((native / 'source-pins.json').read_text())
    version = pins['rustToolchain']
    rustc, cargo, rustdoc = [output('rustup', 'which', '--toolchain', version, tool)
                             for tool in ('rustc', 'cargo', 'rustdoc')]
    if TARGET not in output('rustup', 'target', 'list', '--installed', '--toolchain', version).splitlines():
        raise SystemExit(f'Run rustup target add --toolchain {version} {TARGET}')
    env = dict(os.environ, RUSTC=rustc, RUSTDOC=rustdoc, CARGO_PROFILE_RELEASE_LTO='false',
               IPHONEOS_DEPLOYMENT_TARGET='17.0', CFLAGS_aarch64_apple_ios='-miphoneos-version-min=17.0')
    if offline:
        env['CARGO_NET_OFFLINE'] = 'true'
    python = [sys.executable, '-I', '-B']
    subprocess.run([*python, native / 'prepare_upstream.py', *(['--archive', archive] if archive else [])], check=True)
    subprocess.run([cargo, 'build', '--release', '--locked', '--target', TARGET, '--target-dir', 'target'],
                   cwd=native, env=env, check=True)
    lib = native / 'target' / TARGET / 'release/libdsh_phone_self_runner.a'
    if output('xcrun', 'lipo', '-archs', lib) != 'arm64':
        raise SystemExit('Expected an arm64 device library')
    # Xcode nm cannot parse the newer embedded LLVM metadata in some rust-std
    # members. Extract just this crate's native objects for the export check.
    objects = [name for name in output('xcrun', 'ar', '-t', lib).splitlines()
               if name.startswith('dsh_phone_self_runner-') and name.endswith('.o')]
    if not objects:
        raise SystemExit('No native CoreDevice objects found')
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['xcrun', 'ar', '-x', lib, *objects], cwd=tmp, check=True)
        symbols = output('xcrun', 'nm', '-gjU', *(Path(tmp) / obj for obj in objects)).splitlines()
    missing = {'_dsh_phone_core_' + name for name in EXPORTS} - set(symbols)
    if missing:
        raise SystemExit(f'Missing CoreDevice ABI exports: {sorted(missing)}')
    out = IOS / 'build/PhoneCore'
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as temp:
        stage = Path(temp)
        shutil.copyfile(lib, stage / lib.name)
        shutil.copyfile(native / 'include/dsh_phone_self_runner.h', stage / 'dsh_phone_self_runner.h')
        shutil.copyfile(repo / 'LICENSE', stage / 'AGPL-3.0.txt')
        shutil.copyfile(native / '.upstream/LICENSE.txt', stage / 'LICENSE.idevice.txt')
        shutil.copyfile(native / 'source-pins.json', stage / 'SOURCE.json')
        metadata = stage / 'cargo-metadata.json'
        with metadata.open('wb') as stream:
            subprocess.run([cargo, 'metadata', '--locked', '--format-version', '1'],
                           cwd=native, env=env, stdout=stream, check=True)
        inventory = python + [native / 'license_inventory.py']
        subprocess.run([*inventory, metadata, stage / 'THIRD_PARTY_CRATES.json', stage / 'NOTICES.txt'], check=True)
        subprocess.run([*inventory, '--verify', stage], check=True)
        metadata.unlink()  # Contains local paths. Never embed it in the xctest bundle.
        manifest = {'component': REVISION, 'compiler': output(rustc, '--version'), 'target': TARGET,
                    'idevice': pins['commit'], 'sha256': {p.name: digest(p) for p in sorted(stage.iterdir())}}
        for item in stage.iterdir():
            item.replace(out / item.name)
        (stage / 'manifest.json').write_text(json.dumps(manifest, indent=2, sort_keys=True) + '\n')
        (stage / 'manifest.json').replace(out / 'manifest.json')
        checksums = {**manifest['sha256'], 'manifest.json': digest(out / 'manifest.json')}
        (stage / 'CHECKSUMS.sha256').write_text(''.join(f'{sha}  {name}\n' for name, sha in checksums.items()))
        (stage / 'CHECKSUMS.sha256').replace(out / 'CHECKSUMS.sha256')
    print(f'{out / lib.name}  {manifest["sha256"][lib.name]}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dsh-root', type=Path, default=IOS.parents[1] / 'dsh-Go')
    parser.add_argument('--archive', type=Path, help='Optional local idevice tarball for first-time setup')
    parser.add_argument('--offline', action='store_true', help='Use the existing Cargo cache')
    args = parser.parse_args()
    prepare(args.dsh_root.resolve(), args.archive, args.offline)
