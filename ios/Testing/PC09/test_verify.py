"""Offline tests. No device, personal data, display stream or HID writes."""
import io
import json
import time
import unittest
import uuid
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

from PIL import Image

import verify


def frame(token='234567', *, age=0, wall_age=0, color='white'):
    buffer = io.BytesIO()
    img = Image.new('RGB', (100, 200), 'white')
    img.paste(color, (10, 35, 90, 45))
    img.save(buffer, format='PNG')
    markers = [{'value': 'MIKA'}, {'value': '234567'}, {'value': 'TESTTAP'}]
    with patch.object(verify.subprocess, 'check_output', return_value=json.dumps(markers)):
        return verify.Frame(buffer.getvalue(), token, (time.monotonic() - age, time.time() - wall_age))


class Guards(unittest.IsolatedAsyncioTestCase):
    def test_mismatched_expired_and_consumed(self):
        for item in [frame('456789'), frame(age=11), frame(wall_age=11), frame(wall_age=-60)]:
            with self.assertRaises(verify.Stop):
                item.consume()
        item = frame()
        item.consume()
        with self.assertRaises(verify.Stop):
            item.consume()

    def test_ocr_text_alone_is_not_a_button(self):
        with self.assertRaises(verify.Stop):
            frame().point('TESTTAP')
        self.assertEqual(frame(color='#1e4fd4').point('TESTTAP'), (0.5, 0.2))

    def test_zero_mask_and_unsupported_os_are_read_only(self):
        for mask in [0, None, -1, 140]:
            with self.assertRaises(verify.ReadOnly):
                verify.require_input(SimpleNamespace(product_version='26.6'), mask)

    async def test_invalid_frame_or_edge_gesture_never_dispatches(self):
        hid = AsyncMock()
        for item, xy in [(frame(age=90), (0.5, 0.5)), (frame(), (0.5, 1.0))]:
            with self.assertRaises(verify.Stop):
                await verify.gesture(hid, item, xy)
        hid.send_touchscreen.assert_not_awaited()

    def test_never_stop_another_stream(self):
        sid = uuid.uuid4()
        def session(owner, number, port):
            return {'connection': {'options': {'avcMediaStreamOptionClientSessionID': {'uuid': owner}},
                                   'type': 'video', 'streamConfig': {'DestPort': port, 'RemoteSSRC': number}}}
        status = {'sessions': [session(uuid.uuid4(), 72, 10000), session(sid, 73, 10000)]}
        self.assertEqual(verify.our_ids(status, sid, {'video': 10000}), [73])
        with self.assertRaises(verify.Stop):
            verify.our_ids(status, sid, {'video': 10001})


if __name__ == '__main__':
    unittest.main()
