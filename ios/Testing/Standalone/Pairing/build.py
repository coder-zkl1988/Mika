#!/usr/bin/env python3
"""Build a private Mac-only USB helper against the same reviewed library used on iPhone."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
IOS = HERE.parents[2]
NATIVE = IOS.parents[1] / "dsh-Go/tooling/ios/phone-self-runner"
service = "--service" in sys.argv
OUT = IOS / ("build/pc11/pair-service" if service else "build/pc11/pair-host")
OUT.mkdir(parents=True, exist_ok=True)
manifest = json.loads((IOS / "build/PhoneCore/manifest.json").read_text())
subprocess.run(
    ["git", "-C", NATIVE, "diff", "--exit-code", "--quiet", manifest["component"], "--", "."], check=True
)
subprocess.run([sys.executable, "-I", "-B", NATIVE / "prepare_upstream.py"], check=True)
version = json.loads((NATIVE / "source-pins.json").read_text())["rustToolchain"]


def which(tool):
    return subprocess.check_output(["rustup", "which", "--toolchain", version, tool], text=True).strip()


shutil.copyfile(NATIVE / "Cargo.lock", OUT / "Cargo.lock")
shutil.copyfile(HERE / ("Service.rs" if service else "Host.rs"), OUT / "host.rs")
(OUT / "Cargo.toml").write_text(
    """[package]
name = "mika-rp"
version = "0.1.0"
edition = "2024"
publish = false
[lib]
path = "host.rs"
crate-type = ["staticlib"]
[dependencies]
tokio = { version = "1", features = ["rt", "time", "net", "macros", "sync", "fs", "io-util"] }
uuid = { version = "1", features = ["v4"] }
tracing = { version = "0.1", features = ["max_level_off", "release_max_level_off"] }
zeroize = "1"
idevice = { path = PIN, default-features = false, features = ["ring", "tcp", "remote_pairing", "tunnel_tcp_stack", "rsd"] }
""".replace("PIN", json.dumps(str(NATIVE / ".upstream/idevice")))
)
subprocess.run(
    [
        which("cargo"),
        "build",
        "--offline",
        "-j",
        "5",
        *(["--release", "--target", "aarch64-apple-ios"] if service else []),
    ],
    cwd=OUT,
    check=True,
    env=dict(
        os.environ,
        RUSTC=which("rustc"),
        **(
            {"IPHONEOS_DEPLOYMENT_TARGET": "17.0", "CFLAGS_aarch64_apple_ios": "-miphoneos-version-min=17.0"}
            if service
            else {}
        ),
    ),
)
if service:
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
    subprocess.run(
        [
            "xcrun",
            "--sdk",
            "iphoneos",
            "swiftc",
            "-sdk",
            sdk,
            "-parse-as-library",
            "-swift-version",
            "5",
            "-target",
            "arm64-apple-ios17.0",
            "-import-objc-header",
            HERE / "Service.h",
            HERE / "Service.swift",
            OUT / "target/aarch64-apple-ios/release/libmika_rp.a",
            "-framework",
            "Security",
            "-framework",
            "SystemConfiguration",
            "-lc++",
            "-lz",
            "-liconv",
            "-lresolv",
            "-o",
            OUT / "Board",
        ],
        check=True,
    )
elif "--native-only" not in sys.argv:
    subprocess.run(
        [
            "xcrun",
            "--sdk",
            "macosx",
            "swiftc",
            "-parse-as-library",
            "-swift-version",
            "5",
            "-import-objc-header",
            HERE / "Host.h",
            HERE / "Host.swift",
            HERE / "Envelope.swift",
            OUT / "target/debug/libmika_rp.a",
            "-framework",
            "Security",
            "-framework",
            "SystemConfiguration",
            "-lc++",
            "-lz",
            "-liconv",
            "-lresolv",
            "-o",
            OUT / "usb-pair",
        ],
        check=True,
    )
