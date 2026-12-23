"""Offline report validation. Does not start an app or contact an iPhone."""

import json
import time
import unittest
from unittest.mock import patch

from usb import can_relaunch, ensure_fresh, safe


class ReportTests(unittest.TestCase):
    def setUp(self):
        self.data = dict(
            mode="pair",
            stage="ready",
            started=1,
            received=True,
            tunnelReached=True,
            verified=True,
            lockdownReady=True,
            ddiMounted=True,
            appsConfirmed=True,
            powerOff=False,
            wifiPath="reachable",
            route="loopback",
            cleanup="confirmed",
        )

    def test_ready_requires_all_checks(self):
        self.assertTrue(safe(self.data)["developerReady"])
        for field in ("received", "tunnelReached", "verified", "lockdownReady", "ddiMounted", "appsConfirmed"):
            self.assertFalse(safe({**self.data, field: False})["developerReady"])
            with self.assertRaises(ValueError):
                safe({**self.data, field: 1})
        for change in (
            {"issue": "pairing"},
            {"cleanup": "pending"},
            {"cleanup": "unconfirmed"},
            {"mode": "transfer"},
            {"stage": "not-ready"},
            {"stage": "verifying"},
        ):
            self.assertFalse(safe({**self.data, **change})["developerReady"])

    def test_unknown_strings_and_identifiers_are_not_returned(self):
        blocked = "SYNTHETIC_PRIVATE_INPUT"
        result = safe(
            {
                **self.data,
                "id": blocked,
                "details": blocked,
                "issue": blocked,
                "key": blocked,
                "wifiPath": blocked,
                "route": blocked,
                "cleanup": blocked,
            }
        )
        self.assertNotIn(blocked, json.dumps(result))
        self.assertFalse(result["developerReady"])

    def test_offer_not_reused(self):
        now = time.time()
        offer = dict(id="current", created=now - 978307200, key="public", checkOnly=True)
        with patch("usb.time.time", return_value=now):
            ensure_fresh(offer, "current", "transfer")
            for change in (
                {"id": "old"},
                {"created": offer["created"] - 80},
                {"keyExtra": "unknown"},
                {"checkOnly": 0},
                {"created": float("inf")},
            ):
                with self.assertRaises(ValueError):
                    ensure_fresh({**offer, **change}, "current", "transfer")
            with self.assertRaises(ValueError):
                ensure_fresh(offer, "current", "pair")

    def test_temporary_record_is_not_lost_by_relaunch(self):
        self.assertFalse(can_relaunch(self.data, "transfer"))
        self.assertFalse(can_relaunch(self.data, "pair"))
        self.assertFalse(can_relaunch(self.data, "recheck"))
        remembered = {**self.data, "remembered": True}
        self.assertTrue(can_relaunch(remembered, "recheck"))
        for stage in ("discovering", "waiting", "verifying", "existing"):
            self.assertFalse(can_relaunch({**remembered, "stage": stage}, "recheck"))
        self.assertFalse(can_relaunch({**remembered, "cleanup": "unconfirmed"}, "recheck"))
        self.assertFalse(can_relaunch({}, "pair"))
        self.assertTrue(can_relaunch({"stage": "transfer-ok", "mode": "transfer"}, "pair"))

    def test_unplugged_attempt_kept_separate_from_authentication(self):
        events = [
            dict(time=978307180, wired=True),
            dict(time=978307195, wired=False),
            dict(time=978307220, wired=True),
        ]
        real = {
            **self.data,
            "mode": "recheck",
            "stage": "not-ready",
            "finished": 6,
            "powerOff": True,
            "remembered": True,
            "defaultPort": True,
            "portSource": "bonjour",
            "verified": False,
            "lockdownReady": False,
            "ddiMounted": False,
            "appsConfirmed": False,
            "issue": "pairing",
        }
        result = safe(real, events)
        self.assertTrue(result["usbWindowContainsRun"] and result["unpluggedCheck"])
        self.assertEqual(result["portSource"], "bonjour")
        self.assertTrue(result["defaultPort"])
        self.assertFalse(result["unpluggedPairingVerified"] or result["unpluggedDeveloperReady"])
        partial = safe({**real, "verified": True, "issue": "ddi"}, events)
        self.assertTrue(partial["unpluggedPairingVerified"])
        self.assertFalse(partial["unpluggedDeveloperReady"])

    def test_wired_stale_and_ambiguous_evidence_cannot_pass_detached(self):
        events = [
            dict(time=978307180, wired=True),
            dict(time=978307195, wired=False),
            dict(time=978307220, wired=True),
        ]
        trial = {**self.data, "mode": "recheck", "finished": 6, "powerOff": True}
        self.assertTrue(safe(trial, events)["unpluggedDeveloperReady"])
        self.assertFalse(safe(trial)["unpluggedCheck"])
        for change in (
            {"mode": "pair"},
            {"powerOff": False},
            {"finished": 1},
            {"finished": 20},
            {"finished": None},
            {"started": -8},
            {"stage": "discovering"},
            {"cleanup": "unconfirmed"},
        ):
            report = safe({**trial, **change}, events)
            self.assertFalse(report["unpluggedCheck"] or report["unpluggedDeveloperReady"])

    def test_partial_approval_is_recorded_separately(self):
        result = safe(
            {**self.data, "stage": "not-ready", "verified": True, "appsConfirmed": False, "issue": "ddi"}
        )
        self.assertTrue(result["verified"])
        self.assertFalse(result["developerReady"])


if __name__ == "__main__":
    unittest.main()
