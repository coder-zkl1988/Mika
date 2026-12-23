#!/usr/bin/env python3
"""USB-only Remote Pairing for the two local research fixtures. Never read a system pairing file."""

import argparse
import asyncio
import json
import logging
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import lab

BINARY = lab.OUT / "pair-host/usb-pair"
SERVICE = "com.apple.internal.dt.coredevice.untrusted.tunnelservice"
STAGES = (
    "waiting",
    "discovering",
    "existing",
    "transfer-ok",
    "timeout",
    "cancelled",
    "transfer-failed",
    "verifying",
    "ready",
    "not-ready",
)
CODES = {
    11: "socket",
    12: "xpc",
    13: "xpc-handshake",
    14: "service-greeting",
    15: "open-timeout",
    16: "hello-timeout",
    17: "handshake",
    20: "consent-timeout",
    21: "consent-or-setup",
    22: "missing-peer",
    23: "record-size",
    24: "record-parse",
    25: "secondary-handshake",
    26: "secondary-verify",
    27: "sealing",
    28: "secondary-unconfirmed",
}


def usb(phone):
    if not lab.on_usb(phone) or phone["connectionProperties"].get("transportType") != "wired":
        raise SystemExit("Connect the selected iPhone over USB.")


def download(phone, name, path):
    usb(phone)
    if name not in ("rp-offer.json", "rp-status.json"):
        raise ValueError()
    path.unlink(missing_ok=True)
    lab.ctl(
        phone,
        "copy",
        "from",
        "--domain-type",
        "appDataContainer",
        "--domain-identifier",
        lab.HOST,
        "--source",
        "Documents/" + name,
        "--destination",
        path,
    )
    if not path.is_file() or path.stat().st_size > 2048:
        raise ValueError()
    return json.loads(path.read_bytes())


def safe(data, events=()):
    if (
        not isinstance(data, dict)
        or data.get("stage") not in STAGES
        or data.get("mode") not in ("pair", "transfer", "recheck")
    ):
        raise ValueError()
    result = {"mode": data["mode"], "stage": data["stage"]}
    if not lab.numeric(data.get("started")):
        raise ValueError()
    result["beginUnix"] = round(data["started"] + 978307200, 2)
    for field in (
        "received",
        "tunnelReached",
        "verified",
        "lockdownReady",
        "ddiMounted",
        "appsConfirmed",
        "powerOff",
    ):
        if type(data.get(field)) is not bool:
            raise ValueError()
        result[field] = data[field]
    for field in ("remembered", "defaultPort"):
        if type(data.get(field)) is bool:
            result[field] = data[field]
    if lab.numeric(data.get("finished")):
        result["endUnix"] = round(data["finished"] + 978307200, 2)
    for key, allowed in (
        ("portSource", ("not-requested", "bonjour", "recently-verified", "discovery-failed", "default")),
        ("wifiAtReturn", ("unknown", "unavailable", "reachable")),
        ("route", ("loopback", "local-vpn")),
        ("wifiPath", ("unknown", "unavailable", "reachable")),
        ("cleanup", ("not-started", "pending", "confirmed", "unconfirmed")),
        ("issue", lab.PROBLEMS),
    ):
        if data.get(key) in allowed:
            result[key] = data[key]
    result["developerReady"] = (
        data["stage"] == "ready"
        and data["mode"] != "transfer"
        and data.get("issue") is None
        and result.get("cleanup") == "confirmed"
        and all(
            result[k]
            for k in ("received", "tunnelReached", "verified", "lockdownReady", "ddiMounted", "appsConfirmed")
        )
    )
    begin = result["beginUnix"]
    end = result.get("endUnix")
    result["usbWindowContainsRun"] = lab.numeric(end) and end > begin and lab.within_usb_gap(begin, end, events)
    result["unpluggedCheck"] = (
        result["mode"] == "recheck"
        and result["powerOff"]
        and result["usbWindowContainsRun"]
        and result["stage"] in ("ready", "not-ready")
        and result.get("cleanup") == "confirmed"
    )
    result["unpluggedPairingVerified"] = (
        result["unpluggedCheck"] and result["received"] and result["tunnelReached"] and result["verified"]
    )
    result["unpluggedDeveloperReady"] = result["unpluggedPairingVerified"] and result["developerReady"]
    return result


def read(phone, root):
    return download(phone, "rp-status.json", root / "report.json")


def ensure_fresh(offer, request, action):
    if (
        not isinstance(offer, dict)
        or set(offer) != {"id", "created", "checkOnly", "key"}
        or offer["id"] != request
        or offer["checkOnly"] is not (action == "transfer")
        or not lab.numeric(offer["created"])
        or abs(time.time() - (offer["created"] + 978307200)) > 50
    ):
        raise ValueError()


async def native(phone, args):
    from pymobiledevice3.remote.native_tunnel import NativeRemotedTunnel

    serial = phone["hardwareProperties"]["udid"]
    usb(phone)
    async with NativeRemotedTunnel(serial=serial) as rsd:
        if rsd.udid != serial:
            raise SystemExit("Device changed.")
        endpoint = f"[{rsd.service.address[0]}]:{rsd.get_service_port(SERVICE)}\n".encode()
        usb(phone)
        proc = await asyncio.create_subprocess_exec(
            BINARY, *args, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        try:
            await asyncio.wait_for(proc.communicate(input=endpoint), 191 if args[0] == "pair" else 25)
        finally:
            if proc.returncode is None:
                proc.kill()
                await proc.wait()
        return proc.returncode


def wait_for_result(phone, root, request, action):
    deadline = time.monotonic() + (155 if action != "transfer" else 17)
    last = None
    while time.monotonic() < deadline:
        time.sleep(1.0 if last != "verifying" else 3.0)
        try:
            report = read(phone, root)
        except subprocess.CalledProcessError:
            continue
        if report.get("id") != request or report.get("mode") != action:
            if action == "recheck" and last is None and time.monotonic() + 143 < deadline:
                continue
            raise SystemExit("Stale response. Check the phone.")
        summary = safe(report)
        if summary["stage"] != last:
            print(json.dumps(summary, sort_keys=True), flush=True)
            last = summary["stage"]
        if last not in ("waiting", "discovering", "verifying"):
            return last == "transfer-ok" if action == "transfer" else summary["developerReady"]
    raise SystemExit("No terminal device report. Inspect status without relaunching the app.")


def deliver(phone, root, action):
    request = str(uuid.uuid4()).upper()
    offer_file = root / "offer.json"
    box = root / "sealed.bin"
    usb(phone)
    lab.ctl(phone, "process", "launch", "--terminate-existing", lab.HOST, "--mika-rp", action, request)
    if action == "recheck":
        return wait_for_result(phone, root, request, action)
    deadline = time.monotonic() + 25
    while True:
        time.sleep(0.7)
        if time.monotonic() >= deadline:
            raise SystemExit("No fresh offer. Check the unlocked QA app. No pairing attempted.")
        try:
            report = read(phone, root)
            if report.get("id") != request:
                continue
            if report.get("stage") == "existing":
                raise SystemExit("An existing QA record or locked keychain was detected. Nothing replaced.")
            offer = download(phone, "rp-offer.json", offer_file)
            if offer.get("id") == request:
                ensure_fresh(offer, request, action)
                break
        except subprocess.CalledProcessError:
            continue
    print("Fresh iPhone receiver confirmed.", flush=True)
    args = [action, offer_file, box]
    if action == "pair":
        print("Requesting one iOS consent session for Mika QA. No PIN entry on Mac.", flush=True)
        code = asyncio.run(native(phone, args))
        if code not in (0, 28):
            raise SystemExit("Pairing stopped at " + CODES.get(code, "host") + ". No retry.")
        print("iOS pairing completed. New USB session verified:", code == 0, flush=True)
    else:
        subprocess.run([BINARY, *args], capture_output=True, check=True, timeout=8)
    if not box.is_file() or not 1 <= box.stat().st_size <= 66048:
        raise ValueError()
    usb(phone)
    lab.ctl(
        phone,
        "copy",
        "to",
        "--domain-type",
        "appDataContainer",
        "--domain-identifier",
        lab.HOST,
        "--source",
        box,
        "--destination",
        "tmp/rp-" + request + ".bin",
    )
    print("Encrypted package delivered to the QA app.", flush=True)
    return wait_for_result(phone, root, request, action)


def can_relaunch(previous, action):
    if previous.get("stage") in ("waiting", "existing", "verifying", "discovering"):
        return False
    if previous.get("cleanup") == "unconfirmed":
        return False
    if action == "recheck":
        return previous.get("remembered") is True
    if previous.get("received") or previous.get("remembered"):
        return False
    if action == "pair":
        return previous.get("stage") == "transfer-ok" and previous.get("mode") == "transfer"
    return action == "transfer"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["probe", "transfer", "pair", "recheck", "status"])
    parser.add_argument(
        "--require-usb-gap",
        action="store_true",
        help="Require the current USB gap and a successful phone-only developer session",
    )
    options = parser.parse_args()
    action = options.action
    if options.require_usb_gap and action != "status":
        parser.error("--require-usb-gap only applies to status")
    logging.disable(logging.CRITICAL)
    phone = lab.device()
    usb(phone)
    if lab.ctl(phone, "info", "lockState").get("passcodeRequired") is not False:
        raise SystemExit("Unlock the selected iPhone.")
    with tempfile.TemporaryDirectory(prefix="mika-qa-") as temp:
        root = Path(temp)
        if action == "status":
            events = json.loads(lab.USB_LOG.read_bytes()) if lab.USB_LOG.is_file() else []
            result = safe(read(phone, root), events)
            print(json.dumps(result, sort_keys=True))
            if options.require_usb_gap:
                return result["unpluggedDeveloperReady"]
            return result["developerReady"] or result["stage"] == "transfer-ok"
        subprocess.run([BINARY, "test"], capture_output=True, check=True, timeout=8)
        if action == "probe":
            code = asyncio.run(native(phone, ["probe"]))
            print("Read-only USB pairing handshake:", "passed" if code == 0 else CODES.get(code, "failed"))
            return code == 0
        try:
            previous = safe(read(phone, root))
        except subprocess.CalledProcessError:
            previous = {}
        if not can_relaunch(previous, action):
            raise SystemExit(
                "No relaunch. Check saved state or a pending session on the phone. Run transfer before pairing."
            )
        return deliver(phone, root, action)


if __name__ == "__main__":
    try:
        if not main():
            raise SystemExit(3)
    except Exception as exc:
        raise SystemExit("USB validation stopped: " + type(exc).__name__ + ". No pairing retry.") from None
