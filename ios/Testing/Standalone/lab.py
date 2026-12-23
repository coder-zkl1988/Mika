#!/usr/bin/env python3
"""Install two isolated device labs, start a connected control or read their sanitized result."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
IOS = HERE.parents[1]
OUT = IOS / "build/pc11"
NATIVE = IOS / "build/PhoneCore"
QA = IOS / "build/pc09/derived/Build/Products/Debug-iphoneos/WanDot.app"
HOST = "com.hiyoung.harness.ios.pc11start"
BOARD = "com.hiyoung.harness.ios.pc11board"


def output(*args):
    return subprocess.check_output(args, stderr=subprocess.DEVNULL, timeout=55)


def device():
    inventory = json.loads(output("xcrun", "devicectl", "list", "devices", "--json-output", "-"))["result"]
    phones = [
        d
        for d in inventory["devices"]
        if d["hardwareProperties"].get("reality") == "physical"
        and d["hardwareProperties"].get("deviceType") == "iPhone"
    ]
    if len(phones) != 1 or phones[0]["connectionProperties"].get("pairingState") != "paired":
        raise SystemExit("Connect one paired test iPhone.")
    return phones[0]


def ctl(phone, action, sub, *args):
    return json.loads(
        output(
            "xcrun",
            "devicectl",
            "device",
            action,
            sub,
            "--device",
            phone["identifier"],
            "--timeout",
            "40",
            "--json-output",
            "-",
            *args,
        )
    )["result"]


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run(["shasum", "-a", "256", "--check", "CHECKSUMS.sha256"], cwd=NATIVE, check=True)
    sdk = output("xcrun", "--sdk", "iphoneos", "--show-sdk-path").decode().strip()
    base = [
        "xcrun",
        "--sdk",
        "iphoneos",
        "swiftc",
        "-parse-as-library",
        "-sdk",
        sdk,
        "-target",
        "arm64-apple-ios17.0",
        "-swift-version",
        "5",
        "-strict-concurrency=complete",
        HERE / "Trial.swift",
    ]
    subprocess.run(
        [
            *base,
            HERE / "Board.swift",
            HERE / "../PC09/Fixture.swift",
            "-D",
            "MIKA_STANDALONE_BOARD",
            "-o",
            OUT / "Board",
        ],
        check=True,
    )
    subprocess.run(
        [
            *base,
            HERE / "Controller.swift",
            HERE / "ReadSample.swift",
            HERE / "Pairing/Device.swift",
            HERE / "Pairing/Discovery.swift",
            HERE / "Pairing/Envelope.swift",
            HERE / "LocalRoute.swift",
            IOS / "PhoneResearch/CoreDeviceProbe.swift",
            IOS / "PhoneResearch/BoardMarker.swift",
            IOS / "PhoneResearch/StandaloneReceipt.swift",
            HERE / "InputSample.swift",
            "-D",
            "MIKA_PHONE_CORE",
            "-import-objc-header",
            NATIVE / "dsh_phone_self_runner.h",
            NATIVE / "libdsh_phone_self_runner.a",
            "-framework",
            "Security",
            "-framework",
            "CoreFoundation",
            "-framework",
            "SystemConfiguration",
            "-lc++",
            "-lresolv",
            "-lz",
            "-liconv",
            "-o",
            OUT / "Control",
        ],
        check=True,
    )
    subprocess.run(
        [
            "xcrun",
            "--sdk",
            "macosx",
            "swiftc",
            HERE / "Trial.swift",
            HERE / "TrialTests.swift",
            "-D",
            "MIKA_PHONE_CORE",
            IOS / "PhoneResearch/StandaloneReceipt.swift",
            "-o",
            OUT / "TrialTests",
        ],
        check=True,
    )
    subprocess.run([OUT / "TrialTests"], check=True)
    subprocess.run(
        [
            "xcrun",
            "--sdk",
            "macosx",
            "swiftc",
            "-parse-as-library",
            "-strict-concurrency=complete",
            HERE / "Pairing/Discovery.swift",
            HERE / "Pairing/DiscoveryTests.swift",
            "-o",
            OUT / "DiscoveryTests",
        ],
        check=True,
    )
    subprocess.run([OUT / "DiscoveryTests"], check=True)


def install(phone, *, board_only=False, service_check=False, profile_app=QA, board_binary=None):
    OUT.mkdir(parents=True, exist_ok=True)
    output("codesign", "--verify", "--deep", profile_app)
    if (
        plistlib.loads((profile_app / "Info.plist").read_bytes())["CFBundleIdentifier"]
        != "com.hiyoung.harness.ios.phoneqa"
    ):
        raise SystemExit("Only the QA development profile may be used.")
    profile = profile_app / "embedded.mobileprovision"
    record = plistlib.loads(output("security", "cms", "-D", "-i", profile))
    prefix = record["ApplicationIdentifierPrefix"][0]
    if (
        record["Entitlements"]["application-identifier"] != prefix + ".*"
        or phone["hardwareProperties"]["udid"] not in record["ProvisionedDevices"]
        or not record["Entitlements"].get("get-task-allow")
    ):
        raise SystemExit("Expected a wildcard development profile for this iPhone.")
    with tempfile.TemporaryDirectory(dir=OUT) as temp:
        root = Path(temp)
        output("codesign", "-d", "--extract-certificates=" + str(root / "cert"), profile_app)
        cert = (root / "cert0").read_bytes()
        if cert not in record["DeveloperCertificates"]:
            raise SystemExit("Unexpected identity")
        for target, binary, title, scheme in [
            (BOARD, "Board", "单机清单", "wandot-pc11-board"),
            (HOST, "Control", "豌豆单机", "wandot-pc11-start"),
        ]:
            if target == HOST and (board_only or service_check):
                continue
            app = root / (binary + ".app")
            app.mkdir()
            info = {
                "CFBundleIdentifier": target,
                "CFBundleName": title,
                "CFBundleDisplayName": title,
                "CFBundleExecutable": binary,
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": "5",
                "CFBundlePackageType": "APPL",
                "CFBundleSupportedPlatforms": ["iPhoneOS"],
                "MinimumOSVersion": "17.0",
                "UIDeviceFamily": [1],
                "LSRequiresIPhoneOS": True,
                "UILaunchScreen": {},
                "CFBundleURLTypes": [{"CFBundleURLName": target, "CFBundleURLSchemes": [scheme]}],
                "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
            }
            if service_check:
                info["NSLocalNetworkUsageDescription"] = "仅检查本机 Wi-Fi 接口的配对服务，不连接其他设备。"
            if target == HOST:
                info["NSBonjourServices"] = ["_remotepairing._tcp"]
                info["NSLocalNetworkUsageDescription"] = (
                    "仅核对这台测试手机公布的开发者配对服务端口。不会连接其他手机。"
                )
            (app / "Info.plist").write_bytes(plistlib.dumps(info))
            shutil.copyfile(profile, app / "embedded.mobileprovision")
            source = OUT / "pair-service" if service_check else OUT
            executable = board_binary if board_only and target == BOARD and board_binary else source / binary
            shutil.copy2(executable, app / binary)
            if target == HOST or service_check:
                notices = app / "PhoneCoreNotices"
                notices.mkdir()
                for file in [
                    "SOURCE.json",
                    "AGPL-3.0.txt",
                    "LICENSE.idevice.txt",
                    "NOTICES.txt",
                    "THIRD_PARTY_CRATES.json",
                    "manifest.json",
                ]:
                    shutil.copyfile(NATIVE / file, notices / file)
            ent = root / "development.entitlements"
            ent.write_bytes(
                plistlib.dumps(
                    {
                        "application-identifier": prefix + "." + target,
                        "com.apple.developer.team-identifier": record["TeamIdentifier"][0],
                        "get-task-allow": True,
                    }
                )
            )
            output("codesign", "--sign", hashlib.sha1(cert).hexdigest(), "--entitlements", ent, app)
            output("codesign", "--verify", "--strict", app)
            ctl(phone, "install", "app", app)
            print("Installed", title, flush=True)


MODES = {"control": "mac-control", "manual": "manual", "screen": "manual-screen"}
USB_LOG = OUT / "usb-log.json"


def on_usb(phone):
    needle = phone["hardwareProperties"]["udid"].upper().replace("-", "").encode()
    return bool(needle) and needle in output("ioreg", "-p", "IOUSB", "-l", "-w", "0").upper().replace(b"-", b"")


def watch(phone, seconds):
    """Observe only Mac USB enumeration. No network, device commands, launching or polling the phone."""
    OUT.mkdir(exist_ok=True, parents=True)
    if not on_usb(phone):
        raise SystemExit("Begin the observation with this iPhone connected by USB.")
    limit = time.monotonic() + seconds
    events = []
    while time.monotonic() < limit:
        present = on_usb(phone)
        if not events or present != events[-1]["wired"]:
            events.append({"time": round(time.time(), 2), "wired": present})
            USB_LOG.write_text(json.dumps(events))
            print(json.dumps(events[-1]), flush=True)
            if present and len(events) >= 3:
                return
        time.sleep(0.5)
    raise SystemExit("USB disconnect and reconnect sequence not observed within the time limit.")


def numeric(value):
    return type(value) in (float, int) and math.isfinite(value)


def within_usb_gap(start, finish, events):
    if not numeric(start) or not numeric(finish) or finish < start:
        return False
    for before, unplugged, after in zip(events, events[1:], events[2:]):
        if (
            before.get("wired") is True
            and unplugged.get("wired") is False
            and after.get("wired") is True
            and before["time"] < unplugged["time"] <= start <= finish < after["time"]
        ):
            return True
    return False


PROBLEMS = (
    "record",
    "pairing",
    "tunnel",
    "ddi",
    "runner",
    "session",
    "receipt",
    "service",
    "cleanup",
    "unknown",
)


def summarize(data, kind, events=()):
    """Use allowlisted fields only, and never reinterpret a connected control as a detached run."""
    if (
        not isinstance(data, dict)
        or data.get("initiated") != MODES[kind]
        or type(data.get("rows")) is not int
        or not 12 <= data["rows"] <= 39
        or not numeric(data.get("started"))
    ):
        raise ValueError("Invalid result")
    result = {"initiated": MODES[kind], "beginUnix": round(data["started"] + 978307200, 2)}
    for key in (
        "initialPowerOff",
        "devRoute",
        "bridgePresent",
        "leftForeground",
        "returned",
        "boardPowerOff",
        "endPowerOff",
        "backgroundGranted",
        "loopbackTCP",
        "developerTCP",
    ):
        if type(data.get(key)) is bool:
            result[key] = data[key]
    for key, values in {
        "problem": PROBLEMS,
        "networkAtStart": ("available", "offline"),
        "wifiPathAtStart": ("reachable", "unavailable", "unknown"),
        "wifiPathAtReturn": ("reachable", "unavailable", "unknown"),
        "wifiAtStart": ("address-present", "no-address"),
        "wifiAtReturn": ("address-present", "no-address"),
        "status": (
            "pending",
            "verified",
            "timeout",
            "invalid-reply",
            "open-failed",
            "stopped",
            "interrupted",
            "expired",
            "no-background",
            "power-changed",
            "not-ready",
            "locked",
        ),
        "screen": (
            "not-requested",
            "connecting",
            "ready",
            "sampled",
            "matched",
            "unconfirmed",
            "unreadable",
            "not-ready",
        ),
        "cleanup": ("not-started", "pending", "confirmed", "unconfirmed"),
    }.items():
        if data.get(key) in values:
            result[key] = data[key]
    elapsed = data.get("elapsed")
    if numeric(elapsed) and 0 < elapsed < 45:
        result["elapsed"] = round(elapsed, 4)
    sample = data.get("backgroundSample")
    if numeric(sample) and 0 < sample < result.get("elapsed", 0):
        result["backgroundSample"] = round(sample, 4)
    result["sumMatched"] = (
        type(data.get("output")) is int and data["output"] == data["rows"] * (data["rows"] + 1) // 2
    )
    result["roundTrip"] = (
        "elapsed" in result
        and result.get("leftForeground") is True
        and result.get("returned") is True
        and result.get("status") == "verified"
        and result["sumMatched"]
    )
    if "boardSupply" in data:
        supply = data["boardSupply"]
        if not isinstance(supply, dict) or type(supply.get("interrupted")) is not bool:
            raise ValueError("Invalid board power record")
        for key in ("onOpen", "active", "beforeReply"):
            if supply.get(key) not in ("battery", "charging", "full", "unknown"):
                raise ValueError("Invalid board power sample")
        result["boardSupply"] = {key: supply[key] for key in ("onOpen", "active", "beforeReply", "interrupted")}
        battery = supply["active"] == supply["beforeReply"] == "battery" and not supply["interrupted"]
        if result.get("boardPowerOff") is not battery:
            raise ValueError("Inconsistent board power record")
    result["manualUnpowered"] = (
        result["roundTrip"]
        and kind != "control"
        and all(result.get(key) is True for key in ("initialPowerOff", "boardPowerOff", "endPowerOff"))
    )
    finish = data.get("finished")
    if numeric(finish):
        result["endUnix"] = round(finish + 978307200, 2)
    elif kind == "manual" and "elapsed" in result and "networkAtStart" in data:
        # First-generation tests recorded the start immediately before opening the board.
        result["endUnix"] = result["beginUnix"] + result["elapsed"]
    # The independently sampled continuous-clock duration must fit inside the wall-clock interval.
    # Rounding to hundredths can discard up to 10ms. Do not infer a disconnect through clock changes.
    span = result.get("endUnix", result["beginUnix"]) - result["beginUnix"]
    result["usbWindowContainsRun"] = (
        span > 0
        and span + 0.02 >= result.get("elapsed", 0)
        and within_usb_gap(result["beginUnix"], result.get("endUnix"), events)
    )
    result["usbGapMatched"] = result["manualUnpowered"] and result["usbWindowContainsRun"]
    result["screenConfirmed"] = (
        kind == "screen"
        and result["manualUnpowered"]
        and result.get("bridgePresent") is True
        and data.get("problem") is None
        and result.get("screen") == "matched"
        and result.get("cleanup") == "confirmed"
        and result.get("backgroundGranted") is True
        and "backgroundSample" in result
    )
    return result


def summarize_input(data, events=()):
    if (
        not isinstance(data, dict)
        or data.get("initiated") != "manual-input"
        or not numeric(data.get("started"))
    ):
        raise ValueError("Not an on-device input trial")
    result = {"initiated": "manual-input", "beginUnix": round(data["started"] + 978307200, 2)}
    for key in (
        "initialPowerOff",
        "endPowerOff",
        "backgroundGranted",
        "leftForeground",
        "ticketMatched",
        "devRoute",
    ):
        if type(data.get(key)) is bool:
            result[key] = data[key]
    for key in ("wifiAtStart", "wifiAtReturn"):
        if data.get(key) in ("no-address", "address-present"):
            result[key] = data[key]
    if data.get("status") in (
        "verified",
        "preparing",
        "not-ready",
        "running",
        "stopping",
        "stopped",
        "locked",
        "interrupted",
        "expired",
        "power-changed",
        "unconfirmed",
        "timeout",
        "no-background",
    ):
        result["status"] = data["status"]
    if data.get("problem") in PROBLEMS:
        result["problem"] = data["problem"]
    if data.get("cleanup") in ("confirmed", "unconfirmed", "pending", "not-started"):
        result["cleanup"] = data["cleanup"]
    if numeric(data.get("finished")):
        result["endUnix"] = round(data["finished"] + 978307200, 2)
    elapsed = result.get("endUnix", result["beginUnix"]) - result["beginUnix"]
    result["manualUnpowered"] = result.get("initialPowerOff") is True and result.get("endPowerOff") is True
    result["usbGapMatched"] = result["manualUnpowered"] and within_usb_gap(
        result["beginUnix"], result.get("endUnix"), events
    )
    result["inputConfirmed"] = (
        result["manualUnpowered"]
        and data.get("problem") is None
        and 0 < elapsed <= 135
        and all(result.get(key) is True for key in ("backgroundGranted", "leftForeground", "ticketMatched"))
        and result.get("status") == "verified"
        and result.get("cleanup") == "confirmed"
    )
    return result


def report(phone, kind, legacy=False):
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        target = Path(tmp) / "evidence.json"
        filename = kind + (".json" if legacy else "-v2.json")
        ctl(
            phone,
            "copy",
            "from",
            "--domain-type",
            "appDataContainer",
            "--domain-identifier",
            HOST,
            "--source",
            "Documents/" + filename,
            "--destination",
            target,
        )
        if not target.is_file() or target.stat().st_size > 8192:
            raise ValueError("Invalid result")
        events = json.loads(USB_LOG.read_bytes()) if USB_LOG.is_file() else []
        data = json.loads(target.read_bytes())
        return summarize_input(data, events) if kind == "input" else summarize(data, kind, events)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "action",
        choices=[
            "build",
            "install",
            "control",
            "watch",
            "read-control",
            "read-manual",
            "read-screen",
            "read-input",
        ],
    )
    parser.add_argument("--seconds", type=int, default=600, help="observation limit for watch")
    parser.add_argument(
        "--legacy", action="store_true", help="explicitly read the first-generation control or manual report"
    )
    parser.add_argument(
        "--require-usb-gap", action="store_true", help="require an observed Mac USB gap for manual trials"
    )
    options = parser.parse_args()
    action = options.action
    if options.legacy and action not in ("read-control", "read-manual"):
        parser.error("--legacy only applies to read-control/read-manual")
    if action in ("build", "install"):
        build()
        if action == "install":
            install(device())
        return
    phone = device()
    if action == "watch":
        watch(phone, options.seconds)
        return
    if action == "control":
        if not on_usb(phone):
            raise SystemExit("Use a wired QA iPhone for the connected control.")
        start = time.time()
        ctl(phone, "process", "launch", "--terminate-existing", HOST, "--connected-control")
        # Never relaunch on timeout. Read this control's status only.
        until = time.monotonic() + 25
        while True:
            time.sleep(2)
            try:
                result = report(phone, "control")
            except subprocess.CalledProcessError:
                if time.monotonic() >= until:
                    raise SystemExit("No new control. Check the iPhone for a system dialog.") from None
                continue
            if result["beginUnix"] >= start - 2 and result.get("status") != "pending":
                break
            if time.monotonic() >= until:
                raise SystemExit("No fresh completed control. Check the iPhone for a system dialog.")
    else:
        result = report(phone, action.split("-")[1], options.legacy)
    print(json.dumps(result, sort_keys=True))
    if (
        (not result["inputConfirmed"] if action == "read-input" else not result["roundTrip"])
        or (action == "read-manual" and not result["manualUnpowered"])
        or (action == "read-screen" and not result["screenConfirmed"])
        or (options.require_usb_gap and not result["usbGapMatched"])
    ):
        raise SystemExit(3)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(
            f"{Path(error.cmd[0]).name} failed ({error.returncode}). Check device readiness and report availability."
        ) from None
    except subprocess.TimeoutExpired:
        raise SystemExit("Device command timed out. Verify state before retrying.") from None
    except (ValueError, KeyError, TypeError, OSError, OverflowError):
        raise SystemExit("Invalid input or device report. No action retried.") from None
