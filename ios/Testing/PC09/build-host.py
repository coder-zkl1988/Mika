#!/usr/bin/env python3
"""Build the host-only experiment next to the local PC-09 artifacts, outside Xcode."""
import json
import os
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
IOS = HERE.parents[1]
NATIVE = IOS.parents[1] / 'dsh-Go/tooling/ios/phone-self-runner'
OUT = IOS / 'build/pc09/display-client'
OUT.mkdir(parents=True, exist_ok=True)
manifest = json.loads((IOS / 'build/PhoneCore/manifest.json').read_text())
subprocess.run(['git', '-C', NATIVE, 'diff', '--exit-code', '--quiet', manifest['component'], '--', '.'], check=True)
subprocess.run(['python3', '-I', '-B', NATIVE / 'prepare_upstream.py'], check=True)
version = json.loads((NATIVE / 'source-pins.json').read_text())['rustToolchain']

def which(tool):
    return subprocess.check_output(['rustup', 'which', '--toolchain', version, tool], text=True).strip()

shutil.copyfile(NATIVE / 'Cargo.lock', OUT / 'Cargo.lock')
shutil.copyfile(HERE / 'Display.rs', OUT / 'main.rs')
(OUT/'Cargo.toml').write_text('''[package]
name = "pc09-display"
version = "0.1.0"
edition = "2024"
publish = false
[[bin]]
name = "pc09-display"
path = "main.rs"
[dependencies]
tokio = { version = "1", features = ["rt", "time", "net", "macros", "sync", "fs"] }
uuid = { version = "1", features = ["v4"] }
idevice = { path = PIN, default-features = false, features = ["ring", "tcp", "display_stream", "core_device"] }
'''.replace('PIN', json.dumps(str(NATIVE / '.upstream/idevice'))))
subprocess.run([which('cargo'), 'build', '--offline', '-j', '4'], cwd=OUT, check=True, env=dict(os.environ, RUSTC=which('rustc')))
subprocess.run(['xcrun','--sdk','macosx','swiftc',HERE/'ReadFrame.swift','-o',OUT.parent/'read-frame'], check=True)
