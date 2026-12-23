"""Protocol and recovery checks. No device or developer credentials needed."""

import time
import unittest
from unittest.mock import Mock
import uuid

from bridge import Bridge, Stop, choose, clean_result, check_step


def fixture(status="observed"):
    return dict(
        sequence=1,
        status=status,
        target="board",
        frame=str(uuid.uuid4()).upper(),
        items=[dict(id="e1", role="field", label="Test input", enabled=True, operations=["tap", "type"])],
    )


class Protocol(unittest.TestCase):
    def test_selection_is_physical_usb_and_unique(self):
        p = dict(
            hardwareProperties=dict(udid="AA-BB", reality="physical", deviceType="iPhone"),
            connectionProperties=dict(pairingState="paired", transportType="wired"),
            deviceProperties=dict(developerModeStatus="enabled"),
        )
        other = {**p, "hardwareProperties": {**p["hardwareProperties"], "udid": "CC-DD"}}
        self.assertEqual(choose([p, other], b"AABB"), p)
        for phones, tree in (
            ([p, other], b"AABBCCDD"),
            ([p], b"CCDD"),
            ([{**p, "connectionProperties": {"transportType": "wireless"}}], b"AABB"),
            ([{**p, "deviceProperties": {}}], b"AABB"),
            ([{**p, "connectionProperties": {"transportType": "wired", "pairingState": "unpaired"}}], b"AABB"),
        ):
            with self.assertRaises(Stop):
                choose(phones, tree)

    def test_page_only_contains_allowlisted_content(self):
        wire = fixture()
        wire["secret"] = "DO_NOT_RETURN"
        wire["items"][0]["private"] = "DO_NOT_RETURN"
        view = clean_result(wire, 1, "board")
        self.assertNotIn("DO_NOT_RETURN", str(view))
        for change in (
            {"sequence": 2},
            {"sequence": True},
            {"items": []},
            {"items": wire["items"] * 43},
            {"target": "notes"},
            {"items": [{**wire["items"][0], "operations": ["submit"]}]},
            {"items": [{**wire["items"][0], "enabled": False}]},
        ):
            with self.assertRaises(Stop):
                clean_result({**wire, **change}, 1, "board")
        with self.assertRaises(Stop):
            clean_result({**wire, "target": "notes"}, 1, "notes")

    def test_commands_require_current_enabled_frame(self):
        page = clean_result(fixture(), 1, "board")
        req = dict(action="type", frame=page["frame"], element="e1", text="你好")
        self.assertEqual(check_step(req, page, 2)["text"], "你好")
        for delta in (
            {"element": "e2"},
            {"frame": "old"},
            {"action": "tap_xy"},
            {"action": "scroll"},
            {"text": "send\n"},
            {"text": "密" * 55},
            {"text": ""},
        ):
            with self.assertRaises(Stop):
                check_step({**req, **delta}, page, 3)
        for age in (-1, 45, 120):
            with self.assertRaises(Stop):
                check_step(req, page, age)
        with self.assertRaisesRegex(Stop, "readOnly"):
            check_step(req, {**page, "target": "safari"}, 3)

    def test_unknown_or_busy_task_cannot_steal_the_phone(self):
        b = Bridge()
        b.proc = Mock()
        b.handle = "current"
        b.close = Mock()
        self.assertEqual(b.call(dict(action="stop", handle="other"))["status"], "unknownTask")
        self.assertEqual(b.call(dict(action="start", device="other", target="notes"))["status"], "busy")
        b.close.assert_not_called()

    def test_lost_receipt_is_never_resent(self):
        b = Bridge()
        b.proc = Mock()
        b.handle = "current"
        b.latest = clean_result(fixture(), 1, "board")
        b.observed_at = time.monotonic()
        b.verify = Mock()
        b.close = Mock()

        def lost(*args):
            self.assertEqual(b.latest, {})
            b.sent = True
            raise TimeoutError()

        b.transfer = Mock(side_effect=lost)
        r = b.call(dict(action="tap", handle="current", frame=b.latest["frame"], element="e1"))
        self.assertEqual(r["status"], "uncertain")
        self.assertTrue(r["mayHaveActed"])
        b.transfer.assert_called_once()
        b.close.assert_called_once()

    def test_device_replacement_during_approval_is_rejected(self):
        b = Bridge()
        b.device_key = "first"
        b.device = Mock(return_value={"device": "replacement", "targets": ["board"]})
        b.launch = Mock()
        self.assertEqual(b.call(dict(action="start", device="first", target="board"))["status"], "wrongDevice")
        b.launch.assert_not_called()


if __name__ == "__main__":
    unittest.main()
