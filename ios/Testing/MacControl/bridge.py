#!/usr/bin/env python3
"""Stdio transport for a trusted Mac and one attached physical QA iPhone. No network listener."""

import contextlib
import fcntl
import json
import os
from pathlib import Path
import plistlib
import select
import signal
import subprocess
import sys
import tempfile
import time
import uuid

IOS = Path(__file__).resolve().parents[2]
OUT = IOS / "build/mac-phone"
PRODUCTS = OUT / "derived/Build/Products"
RUNNER = "com.hiyoung.harness.ios.research.macusb.xctrunner"
TARGETS = {
    "board": "com.hiyoung.harness.ios.pc11board",
    "calculator": "com.apple.calculator",
    "safari": "com.apple.mobilesafari",
    "notes": "com.apple.mobilenotes",
    "xiaohongshu": "com.xingin.discover",
    "douyin": "com.ss.iphone.ugc.Aweme",
}
WRITES = {"tap", "scroll", "type"}
ROLES = {"button", "text", "list", "field", "link"}
REASONS = {"invalid", "unavailable", "stale", "privateScreen", "targetChanged", "timeout", "uncertain"}


class Stop(Exception):
    """A known status without raw device or XCTest text."""


def guard(condition, status):
    if not condition:
        raise Stop(status)


def device_command(*args):
    result = subprocess.run(
        ["/usr/bin/xcrun", "devicectl", *args, "--timeout", "7", "--json-output", "-"],
        capture_output=True,
        timeout=10,
        check=True,
    )
    return json.loads(result.stdout)["result"]


def wired():
    return (
        subprocess.check_output(
            ["/usr/sbin/ioreg", "-p", "IOUSB", "-l", "-w", "0"], stderr=subprocess.DEVNULL, timeout=4
        )
        .upper()
        .replace(b"-", b"")
    )


def serial(phone):
    return phone["hardwareProperties"]["udid"].replace("-", "").upper().encode()


def choose(phones, tree):
    matches = []
    for p in phones:
        hw = p["hardwareProperties"]
        if (
            hw.get("reality") == "physical"
            and hw.get("deviceType") == "iPhone"
            and hw.get("udid")
            and serial(p) in tree
        ):
            matches.append(p)
    guard(len(matches) == 1, "multiple" if matches else "disconnected")
    phone = matches[0]
    guard(phone["connectionProperties"].get("transportType") == "wired", "disconnected")
    guard(phone["connectionProperties"].get("pairingState") == "paired", "unpaired")
    guard(phone["deviceProperties"].get("developerModeStatus") == "enabled", "developerMode")
    return phone


def get_plan():
    plans = list(PRODUCTS.glob("PhoneResearch_iphoneos*.xctestrun"))
    guard(len(plans) == 1, "notPrepared")
    plan = plistlib.loads(plans[0].read_bytes())
    info = plan["PhoneResearch"]
    guard(info["TestHostBundleIdentifier"] == RUNNER and info["IsUITestBundle"], "notPrepared")
    return plan


def clean_result(reply, seq, target):
    guard(
        isinstance(reply, dict) and type(reply.get("sequence")) is int and reply["sequence"] == seq, "badReply"
    )
    status = reply.get("status")
    if seq == 0:
        guard(status == "ready", "badReply")
        return {"status": "ready"}
    if status in REASONS:
        return {"status": status, "mayHaveActed": reply.get("mayHaveActed") is not False}
    guard(status == "observed" and target in TARGETS and reply.get("target") == target, "badReply")
    items = reply.get("items")
    guard(isinstance(items, list) and 0 < len(items) <= 42, "badReply")
    controls = []
    for n, item in enumerate(items, 1):
        guard(
            isinstance(item, dict)
            and item.get("id") == "e" + str(n)
            and item.get("role") in ROLES
            and isinstance(item.get("label"), str)
            and 0 < len(item["label"]) <= 512
            and type(item.get("enabled")) is bool
            and isinstance(item.get("operations"), list)
            and len(item["operations"]) <= 2
            and all(op in WRITES for op in item["operations"])
            and (not item["operations"] or (target == "board" and item["enabled"]))
            and set(item["operations"]).issubset(
                {"button": {"tap"}, "field": {"tap", "type"}, "list": {"scroll"}}.get(item["role"], set())
            ),
            "badReply",
        )
        controls.append({key: item[key] for key in ("id", "role", "label", "enabled", "operations")})
    guard(
        isinstance(reply.get("frame"), str) and str(uuid.UUID(reply["frame"])).upper() == reply["frame"],
        "badReply",
    )
    result = {"status": "observed", "target": target, "frame": reply["frame"], "controls": controls}
    for key in ("changed", "textMatched"):
        if type(reply.get(key)) is bool:
            result[key] = reply[key]
    guard(len(json.dumps(result, ensure_ascii=False).encode()) < 24576, "badReply")
    return result


def check_step(request, previous, elapsed):
    action = request.get("action")
    guard(action in WRITES, "invalid")
    guard(previous.get("target") == "board", "readOnly")
    guard(0 <= elapsed < 45 and request.get("frame") and previous.get("frame") == request.get("frame"), "stale")
    selected = next((x for x in previous["controls"] if x["id"] == request.get("element")), None)
    guard(selected and selected["enabled"] and action in selected["operations"], "invalid")
    step = dict(op=action, frame=request["frame"], element=selected["id"])
    if action == "scroll":
        guard(request.get("direction") in ("up", "down"), "invalid")
        step["text"] = request["direction"]
    elif action == "type":
        text = request.get("text")
        guard(isinstance(text, str) and 0 < len(text.encode()) <= 160 and text.isprintable(), "invalid")
        step["text"] = text
    return step


class Bridge:
    def __init__(self):
        self.phone = self.device_key = self.proc = self.lock = self.plan = self.directory = None
        self.sent = False
        self.expires = self.handle = None
        self.latest = {}
        self.seq = 0
        self.clean = True

    def ctl(self, action, sub, *args):
        return device_command("device", action, sub, "--device", self.phone["identifier"], *args)

    def verify(self):
        guard(self.phone is not None and serial(self.phone) in wired(), "disconnected")
        lock = self.ctl("info", "lockState")
        guard(lock.get("passcodeRequired") is False and lock.get("unlockedSinceBoot") is True, "locked")
        if self.expires is not None:
            guard(time.monotonic() < self.expires, "expired")

    def device(self):
        guard(self.proc is None, "busy")
        guard(self.clean, "cleanupUnknown")
        phone = choose(device_command("list", "devices")["devices"], wired())
        if self.phone is None or serial(phone) != serial(self.phone):
            self.device_key = uuid.uuid4().hex
        self.phone = phone
        self.verify()
        get_plan()
        ddi = self.ctl("info", "ddiServices")
        guard(ddi.get("ddiMetadata", {}).get("isUsable") is True, "ddi")
        identifiers = {
            item.get("bundleIdentifier") for item in self.ctl("info", "apps", "--include-all-apps")["apps"]
        }
        targets = [key for key, bid in TARGETS.items() if bid in identifiers]
        version = phone["deviceProperties"].get("osVersionNumber", "")
        return {
            "status": "ready",
            "device": self.device_key,
            "targets": targets,
            "os": version
            if isinstance(version, str) and all(c.isdecimal() or c == "." for c in version)
            else "",
        }

    def launch(self):
        self.lock = (OUT / "session.lock").open("a")
        try:
            fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Stop("busy") from None
        self.run_id = str(uuid.uuid4())
        self.seq = 0
        self.directory = tempfile.TemporaryDirectory(prefix="mika-qa-", dir=OUT)
        plan = get_plan()
        info = plan["PhoneResearch"]
        info["EnvironmentVariables"]["MIKA_MAC_USB_RUN"] = self.run_id
        info["SystemAttachmentLifetime"] = "deleteOnSuccess"
        info["PreferredScreenCaptureFormat"] = "screenshots"
        info["OnlyTestIdentifiers"] = ["MacPhoneControlTests/testUSBSession"]
        self.plan = PRODUCTS / ("session-" + self.run_id + ".xctestrun")
        with self.plan.open("xb") as file:
            plistlib.dump(plan, file)
        command = [
            "/usr/bin/xcodebuild",
            "test-without-building",
            "-xctestrun",
            str(self.plan),
            "-destination",
            "platform=iOS,id=" + self.phone["hardwareProperties"]["udid"],
            "-only-testing:PhoneResearch/MacPhoneControlTests/testUSBSession",
            "-parallel-testing-enabled",
            "NO",
            "-collect-test-diagnostics",
            "never",
            "-resultBundlePath",
            self.directory.name + "/result.xcresult",
        ]
        self.proc = subprocess.Popen(
            command,
            cwd=self.directory.name,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        self.expires = time.monotonic() + 295
        self.response(0, 70)

    def transfer(self, seq, outgoing, body=None):
        guard(self.proc is not None and self.proc.poll() is None, "runnerExited")
        filename = "mika-usb-" + self.run_id + "-" + str(seq) + (".in" if outgoing else ".out")
        local = Path(self.directory.name) / filename
        remote = "tmp/" + filename
        args = ("--domain-type", "appDataContainer", "--domain-identifier", RUNNER)
        local.unlink(missing_ok=True)
        try:
            if outgoing:
                packet = dict(body, run=self.run_id, sequence=seq, expires=time.time() + 25)
                payload = json.dumps(packet, ensure_ascii=False).encode()
                guard(len(payload) <= 4096, "invalid")
                local.write_bytes(payload)
                self.sent = body["op"] not in ("read", "stop")
                self.ctl("copy", "to", *args, "--source", local, "--destination", remote)
            else:
                self.ctl("copy", "from", *args, "--source", remote, "--destination", local)
                guard(local.is_file() and local.stat().st_size <= 24576, "badReply")
                return json.loads(local.read_bytes())
        finally:
            local.unlink(missing_ok=True)

    def response(self, seq, wait):
        deadline = time.monotonic() + wait
        while time.monotonic() < deadline:
            guard(self.proc.poll() is None, "runnerExited")
            guard(serial(self.phone) in wired(), "disconnected")
            try:
                value = self.transfer(seq, False)
            except subprocess.CalledProcessError:
                time.sleep(0.38)
                continue
            return clean_result(value, seq, self.target)
        raise Stop("timeout")

    def dispatch(self, request):
        self.sent = False
        guard(isinstance(request, dict) and isinstance(request.get("action"), str), "invalid")
        action = request["action"]
        if action == "device":
            return self.device()
        if action == "start":
            guard(self.proc is None, "busy")
            guard(self.device_key and request.get("device") == self.device_key, "wrongDevice")
            selected = request.get("target")
            guard(selected in TARGETS, "invalid")
            info = self.device()
            guard(info["device"] == request["device"], "wrongDevice")
            guard(selected in info["targets"], "notInstalled")
            self.target = selected
            self.launch()
            self.handle = uuid.uuid4().hex
            step = {"op": "start", "target": self.target}
        else:
            guard(self.proc and self.handle and request.get("handle") == self.handle, "unknownTask")
            if action == "stop":
                self.close()
                return {"status": "stopped" if self.clean else "cleanupUnknown"}
            if action == "read":
                step = {"op": "read"}
            else:
                step = check_step(request, self.latest, time.monotonic() - self.observed_at)
        self.verify()
        guard(self.seq < 34, "expired")
        self.latest = {}
        self.seq += 1
        self.transfer(self.seq, True, step)
        result = self.response(self.seq, 28)
        if result["status"] != "observed":
            self.sent = result.get("mayHaveActed", False)
            self.close()
            return dict(result, cleanup=self.clean)
        self.verify()
        self.observed_at = time.monotonic()
        self.sent = False
        self.latest = result
        return dict(result, handle=self.handle)

    def call(self, request):
        try:
            return self.dispatch(request)
        except Exception as error:
            status = error.args[0] if isinstance(error, Stop) else "unavailable"
            may_have_acted = self.sent
            if status not in ("unknownTask", "busy") or not self.proc:
                self.close()
            return dict(
                status="uncertain" if may_have_acted else status,
                mayHaveActed=may_have_acted,
                cleanup=self.clean,
            )

    def close(self):
        proc = self.proc
        if proc is not None:
            if proc.poll() is None:
                with contextlib.suppress(Exception):
                    if serial(self.phone) in wired():
                        self.transfer(self.seq + 1, True, {"op": "stop"})
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.clean = False
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(proc.pid, signal.SIGTERM)
                try:
                    proc.wait(timeout=4)
                except subprocess.TimeoutExpired:
                    with contextlib.suppress(ProcessLookupError):
                        os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()
            self.clean = self.clean and proc.returncode == 0
        if self.plan:
            self.plan.unlink(missing_ok=True)
        if self.directory:
            self.directory.cleanup()
        if self.lock:
            self.lock.close()
        self.proc = self.handle = self.directory = self.plan = self.expires = self.lock = None
        self.latest = {}


def main():
    os.umask(0o077)
    if sys.argv[1:] != ["--stdio"]:
        raise SystemExit("This adapter requires --stdio.")
    client = Bridge()

    def stop(signum, frame):
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, stop)
    try:
        while True:
            cutoff = time.monotonic() + (75 if client.proc else 305)
            while not select.select([sys.stdin], [], [], 2)[0]:
                if time.monotonic() >= cutoff or (client.proc and client.proc.poll() is not None):
                    return
                if client.phone and serial(client.phone) not in wired():
                    return
            line = sys.stdin.buffer.readline(8193)
            if not line or len(line) > 8192 or not line.endswith(b"\n"):
                break
            result = client.call(json.loads(line))
            print(json.dumps(result, ensure_ascii=False, separators=(",", ":")), flush=True)
    except (ValueError, OSError):
        pass
    finally:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        client.close()


if __name__ == "__main__":
    main()
