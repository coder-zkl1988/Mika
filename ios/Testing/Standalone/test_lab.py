"""Offline acceptance checks for PC-11. No device commands."""

import importlib.util
import json
import plistlib
import tempfile
from pathlib import Path
import unittest

from lab import summarize, summarize_input, within_usb_gap


class Acceptance(unittest.TestCase):
    def setUp(self):
        self.events = [
            dict(time=999999980, wired=True),
            dict(time=999999990, wired=False),
            dict(time=1000000015, wired=True),
        ]
        self.data = dict(
            initiated="manual",
            rows=20,
            started=1000000000 - 978307200,
            finished=1000000003 - 978307200,
            initialPowerOff=True,
            boardPowerOff=True,
            endPowerOff=True,
            leftForeground=True,
            returned=True,
            elapsed=2.3,
            status="verified",
            bridgePresent=True,
            backgroundGranted=True,
            backgroundSample=0.72,
            output=210,
        )

    def test_input_needs_separate_approved_runner_report(self):
        with self.assertRaises(ValueError):
            summarize_input(self.data)
        data = {**self.data, "initiated": "manual-input", "ticketMatched": True, "cleanup": "confirmed"}
        report = summarize_input(data, self.events)
        self.assertTrue(report["inputConfirmed"] and report["usbGapMatched"])
        self.assertNotIn("roundTrip", report)
        for change in (
            {"ticketMatched": 1},
            {"cleanup": "unconfirmed"},
            {"status": "expired"},
            {"backgroundGranted": False},
            {"leftForeground": False},
            {"initialPowerOff": False},
            {"endPowerOff": False},
            {"finished": None},
            {"finished": data["started"] + 145},
        ):
            self.assertFalse(summarize_input({**data, **change}, self.events)["inputConfirmed"])

    def test_cooperation_does_not_prove_input_or_screen(self):
        result = summarize(self.data, "manual", self.events)
        self.assertTrue(result["roundTrip"] and result["manualUnpowered"] and result["usbGapMatched"])
        self.assertFalse(result["screenConfirmed"])

    def test_must_be_started_on_the_phone(self):
        self.data["initiated"] = "mac-control"
        result = summarize(self.data, "control", self.events)
        self.assertTrue(result["roundTrip"])
        self.assertFalse(result["manualUnpowered"] or result["usbGapMatched"])
        with self.assertRaises(ValueError):
            summarize(self.data, "manual")

    def test_power_must_be_known_at_both_ends(self):
        for key in ("initialPowerOff", "boardPowerOff", "endPowerOff"):
            for false_like in (False, None, 1, "true"):
                result = summarize({**self.data, key: false_like}, "manual", self.events)
                self.assertFalse(result["manualUnpowered"])
                self.assertFalse(result["usbGapMatched"])

    def test_stale_partial_or_inconsistent_reports(self):
        for item in (
            {"output": 1},
            {"output": 210.0},
            {"status": "timeout"},
            {"returned": False},
            {"leftForeground": False},
            {"elapsed": None},
            {"elapsed": 45},
            {"elapsed": -1},
            {"elapsed": float("nan")},
        ):
            self.assertFalse(summarize({**self.data, **item}, "manual")["roundTrip"])
        for invalid in ({"rows": True}, {"rows": 11}, {"rows": 40}, {"started": "yesterday"}):
            with self.assertRaises(ValueError):
                summarize({**self.data, **invalid}, "manual")

    def test_no_material_or_arbitrary_strings_printed(self):
        secret = "NOT_FOR_REPORT"
        result = summarize(
            {
                **self.data,
                "id": secret,
                "status": secret,
                "details": secret,
                "screen": secret,
                "networkAtStart": secret,
                "devRoute": secret,
            },
            "manual",
        )
        self.assertNotIn(secret, json.dumps(result))

    def test_usb_observation_is_preserved_when_power_is_inconclusive(self):
        report = summarize({**self.data, "boardPowerOff": False}, "manual", self.events)
        self.assertTrue(report["usbWindowContainsRun"] and report["roundTrip"])
        self.assertFalse(report["usbGapMatched"] or report["manualUnpowered"])

    def test_foreground_board_power_and_return_are_independent_samples(self):
        supply = dict(onOpen="unknown", active="battery", beforeReply="battery", interrupted=False)
        report = {
            **self.data,
            "boardSupply": supply,
            "wifiPathAtStart": "unavailable",
            "wifiPathAtReturn": "unavailable",
        }
        passed = summarize(report, "manual", self.events)
        self.assertTrue(passed["usbWindowContainsRun"] and passed["usbGapMatched"])
        self.assertEqual(passed["boardSupply"]["onOpen"], "unknown")
        for bad in ({"active": "charging"}, {"beforeReply": "unknown"}, {"interrupted": True}):
            changed = {**report, "boardSupply": {**supply, **bad}}
            with self.assertRaises(ValueError):
                summarize(changed, "manual", self.events)
            failed = summarize({**changed, "boardPowerOff": False}, "manual", self.events)
            self.assertFalse(failed["usbGapMatched"])
        for bad in ({"active": "unlisted"}, {"interrupted": 0}, {"beforeReply": None}):
            with self.assertRaises(ValueError):
                summarize({**report, "boardSupply": {**supply, **bad}}, "manual", self.events)

    def test_usb_gap_is_separate_evidence(self):
        self.assertFalse(summarize(self.data, "manual")["usbGapMatched"])
        for begin, finish in ((999999989, 1000000003), (1000000001, 1000000015), (1000000004, 1000000003)):
            self.assertFalse(within_usb_gap(begin, finish, self.events))
        for events in ([], self.events[:2], self.events[1:], list(reversed(self.events))):
            self.assertFalse(within_usb_gap(1000000000, 1000000001, events))

    def test_contradictory_diagnoses_and_times_never_pass(self):
        self.assertFalse(summarize({**self.data, "elapsed": 0}, "manual", self.events)["roundTrip"])
        self.assertFalse(
            summarize({**self.data, "finished": self.data["started"] + 0.3}, "manual", self.events)[
                "usbGapMatched"
            ]
        )
        fault = {
            **self.data,
            "initiated": "manual-input",
            "ticketMatched": True,
            "cleanup": "confirmed",
            "problem": "tunnel",
        }
        self.assertFalse(summarize_input(fault, self.events)["inputConfirmed"])
        self.assertEqual(summarize_input(fault)["problem"], "tunnel")
        self.assertNotIn("problem", summarize_input({**fault, "problem": "NOT_FOR_REPORT"}))
        self.assertFalse(
            summarize({**fault, "initiated": "manual-screen", "screen": "matched"}, "screen")["screenConfirmed"]
        )

    def test_public_archive_detects_research_components(self):
        path = Path(__file__).resolve().parents[1] / "check-phone-archive.py"
        spec = importlib.util.spec_from_file_location("isolation", path)
        checker = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(checker)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "Products/Applications/WanDot.app"
            app.mkdir(parents=True)
            (app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "WanDot"}))
            exe = app / "WanDot"
            exe.write_bytes(b"clean")
            self.assertFalse(checker.check(root, unsigned=True))
            for word in (
                "pc11start",
                "pc11board",
                "wandot-pc11-board",
                "DSH_PHONE_READY_V1:",
                "DSH_PHONE_RUN_ID",
                "--connected-control",
                "--xc-control",
                "StandaloneReceipt",
                "PairDiscovery",
                "PairEnvelope",
                "--mika-rp",
                "--rp-greeting-only",
                "mika_local_rp_greeting",
                "_remotepairing._tcp",
                "rp-status.json",
                "dsh_phone_core_start_bytes",
                "dsh_phone_xctest_start_bytes",
            ):
                exe.write_bytes(word.encode())
                self.assertTrue(checker.check(root, unsigned=True), word)

    def test_legacy_report_requires_separate_command(self):
        self.data.pop("finished")
        self.assertFalse(summarize(self.data, "manual", self.events)["usbGapMatched"])
        self.data["networkAtStart"] = "offline"
        self.assertTrue(summarize(self.data, "manual", self.events)["usbGapMatched"])

    def test_screen_requires_native_read_and_cleanup(self):
        self.data.update(initiated="manual-screen", screen="matched", cleanup="confirmed")
        self.assertTrue(summarize(self.data, "screen", self.events)["screenConfirmed"])
        for change in (
            {"bridgePresent": False},
            {"backgroundGranted": False},
            {"screen": "sampled"},
            {"cleanup": "unconfirmed"},
            {"endPowerOff": False},
            {"backgroundSample": None},
            {"backgroundSample": 3.0},
        ):
            self.assertFalse(summarize({**self.data, **change}, "screen", self.events)["screenConfirmed"])


if __name__ == "__main__":
    unittest.main()
