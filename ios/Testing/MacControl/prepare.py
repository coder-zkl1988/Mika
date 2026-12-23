#!/usr/bin/env python3
"""Build the isolated XCTest runner for a Mac-assisted session. No VPN or on-device RP required."""

from pathlib import Path
import argparse
import json
import sys
import os
import plistlib
import subprocess

IOS = Path(__file__).resolve().parents[2]
OUT = IOS / "build/mac-phone"
BASE = "com.hiyoung.harness.ios.research.macusb.xctrunner"


def prepare(install_board=False):
    OUT.mkdir(parents=True, exist_ok=True)
    qa = IOS / "build/pc09/derived/Build/Products/Debug-iphoneos/WanDot.app"
    team = os.environ.get("DEVELOPMENT_TEAM")
    if not team and (qa / "embedded.mobileprovision").is_file():
        result = subprocess.check_output(
            ["/usr/bin/security", "cms", "-D", "-i", qa / "embedded.mobileprovision"], stderr=subprocess.DEVNULL
        )
        team = plistlib.loads(result)["TeamIdentifier"][0]
    if not team or not team.isalnum():
        raise SystemExit("Use DEVELOPMENT_TEAM with the local Apple development team.")
    (OUT / "Empty.entitlements").write_bytes(plistlib.dumps({}))
    command = [
        "/usr/bin/xcodebuild",
        "-project",
        "HiYoung.xcodeproj",
        "-scheme",
        "PhoneResearch",
        "-configuration",
        "Debug",
        "-destination",
        "generic/platform=iOS",
        "-derivedDataPath",
        str(OUT / "derived"),
        "DEVELOPMENT_TEAM=" + team,
        "CODE_SIGN_ENTITLEMENTS=build/mac-phone/Empty.entitlements",
        "HIYOUNG_BUNDLE_SUFFIX=.phoneqa",
        "MIKA_COREDEVICE=NO",
        "MIKA_MAC_USB=YES",
        "-parallel-testing-enabled",
        "NO",
        "build-for-testing",
    ]
    proc = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=360, cwd=IOS)
    if proc.returncode:
        for line in proc.stdout.decode(errors="replace").splitlines():
            if "error:" in line and "/MacPhoneControlTests.swift:" in line:
                print(line.split("/MacPhoneControlTests.swift:")[-1][:200])
        raise SystemExit("Mac research build failed. Check the QA team, local profiles and SDK.")
    products = OUT / "derived/Build/Products"
    (plan,) = products.glob("PhoneResearch_iphoneos*.xctestrun")
    config = plistlib.loads(plan.read_bytes())["PhoneResearch"]
    if config["TestHostBundleIdentifier"] != BASE:
        raise SystemExit("Wrong QA runner target")
    app = products / "Debug-iphoneos/PhoneResearch-Runner.app"
    subprocess.run(
        ["/usr/bin/codesign", "--verify", "--strict", "--deep", app], capture_output=True, check=True
    )
    binary = (app / "PlugIns/PhoneResearch.xctest/PhoneResearch").read_bytes()
    if b"MIKA_MAC_USB_RUN" not in binary or b"dsh_phone_" in binary:
        raise SystemExit("Wrong QA build flags")
    if install_board:
        sys.path.insert(0, str(IOS / "Testing/Standalone"))
        import lab

        target = products / "Debug-iphoneos/WanDot.app"
        phone = lab.device()
        if not lab.on_usb(phone) or lab.ctl(phone, "info", "lockState").get("passcodeRequired") is not False:
            raise SystemExit("Connect and unlock one QA iPhone.")
        sdk = lab.output("/usr/bin/xcrun", "--sdk", "iphoneos", "--show-sdk-path").decode().strip()
        subprocess.run(
            [
                "/usr/bin/xcrun",
                "--sdk",
                "iphoneos",
                "swiftc",
                "-parse-as-library",
                "-target",
                "arm64-apple-ios17.0",
                "-sdk",
                sdk,
                "-swift-version",
                "5",
                "-strict-concurrency=complete",
                "-D",
                "MIKA_STANDALONE_BOARD",
                "Testing/Standalone/Trial.swift",
                "Testing/Standalone/Board.swift",
                "Testing/PC09/Fixture.swift",
                "-o",
                OUT / "Board",
            ],
            cwd=IOS,
            check=True,
        )
        lab.install(phone, board_only=True, profile_app=target, board_binary=OUT / "Board")
    print(json.dumps({"signed": True, "macUsb": True, "phoneCore": False, "target": "PhoneResearch"}))


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser(description=__doc__)
        parser.add_argument(
            "--install-board",
            action="store_true",
            help="Install only the synthetic test board on one authorized iPhone",
        )
        prepare(parser.parse_args().install_board)
    except Exception as error:
        raise SystemExit(type(error).__name__) from None
