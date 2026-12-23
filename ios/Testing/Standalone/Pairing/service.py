#!/usr/bin/env python3
"""One non-authenticating loopback service check, temporarily using only the PC-11 board slot."""

import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import lab


def host_process(phone):
    processes = lab.ctl(phone, "info", "processes")["runningProcesses"]
    return {
        p.get("processIdentifier")
        for p in processes
        if p.get("executable", "").endswith("/Control.app/Control")
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--ipv6-only", action="store_true", help="Check ::1 instead of 127.0.0.1")
    group.add_argument("--self-wifi", action="store_true", help="Use the phone’s own en0 address only")
    args = parser.parse_args()
    v6 = args.ipv6_only
    phone = lab.device()
    if not lab.on_usb(phone) or lab.ctl(phone, "info", "lockState").get("passcodeRequired") is not False:
        raise SystemExit("An unlocked, wired QA iPhone is required.")
    if not (lab.OUT / "Board").is_file() or not (lab.OUT / "pair-service/Board").is_file():
        raise SystemExit("First compile the board and diagnostic.")
    original = host_process(phone)
    lab.install(phone, board_only=True, service_check=True)
    try:
        start = time.time()
        lab.ctl(
            phone,
            "process",
            "launch",
            "--terminate-existing",
            lab.BOARD,
            "--rp-greeting-only",
            *(["--ipv6-only"] if v6 else ["--self-wifi"] if args.self_wifi else []),
        )
        with tempfile.TemporaryDirectory(dir=lab.OUT) as tmp:
            report = Path(tmp) / "state.json"
            for _ in range(10):
                time.sleep(1.5)
                report.unlink(missing_ok=True)
                try:
                    lab.ctl(
                        phone,
                        "copy",
                        "from",
                        "--domain-type",
                        "appDataContainer",
                        "--domain-identifier",
                        lab.BOARD,
                        "--source",
                        "Documents/rp-greeting.json",
                        "--destination",
                        report,
                    )
                except subprocess.CalledProcessError:
                    continue
                data = json.loads(report.read_bytes())
                if (
                    data["timestamp"] < start - 2
                    or data.get("family") != (6 if v6 else 4)
                    or data.get("wifi") != int(args.self_wifi)
                ):
                    continue
                code = data["code"]
                labels = (
                    "valid",
                    "unreachable",
                    "non-RP response",
                    "timeout",
                    "unavailable",
                    "peer closed before complete response",
                    "connection reset",
                    "broken pipe",
                    "permission denied",
                    "socket error",
                    "unexpected handshake format",
                    "invalid message",
                    "no eligible local interface",
                )
                if type(code) is int and 0 <= code < len(labels):
                    print(
                        "self-WiFi" if args.self_wifi else "IPv6" if v6 else "IPv4",
                        "device local RP greeting:",
                        labels[code],
                        flush=True,
                    )
                    return code
                raise ValueError()
            raise SystemExit("No fresh result.")
    finally:
        lab.install(phone, board_only=True)
        unchanged = bool(original) and host_process(phone) == original
        if unchanged:
            lab.ctl(phone, "process", "launch", lab.HOST)
        print("Board restored. Existing host still running:", unchanged, flush=True)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        raise SystemExit("Check failed: " + type(exc).__name__ + ". Inspect board installation.") from None
