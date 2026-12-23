#!/usr/bin/env python3
"""Mac-assisted CoreDevice validation. Only the signed PC09 test destination accepts touches.

Use an unlocked, paired QA device. Never save frames, inventories, device IDs or raw service replies.
"""
import argparse
import asyncio
import contextlib
import io
import json
import logging
from pathlib import Path
import secrets
import subprocess
import time
import uuid

from PIL import Image
from pymobiledevice3.exceptions import DeviceVersionNotSupportedError
from pymobiledevice3.remote.native_tunnel import NativeRemotedTunnel
from pymobiledevice3.remote.core_device.app_service import AppServiceService
from pymobiledevice3.remote.core_device.display_service import DisplayService, require_video_stream_support
from pymobiledevice3.remote.core_device.screen_capture_service import ScreenCaptureService
from pymobiledevice3.remote.core_device.screen_stream import open_media_receiver
from pymobiledevice3.remote.core_device.hid_service import (
    UniversalHIDServiceService, TOUCHSCREEN_STATE_CONTACT, TOUCHSCREEN_STATE_RELEASE, TOUCH_AUTH_SETTLE_SECONDS,
)

IOS = Path(__file__).resolve().parents[2]
SOURCE = 'com.hiyoung.harness.ios.pc09origin'
DEST = 'com.hiyoung.harness.ios.pc09fixture'
READER = IOS / 'build/pc09/read-frame'


class ReadOnly(Exception):
    """The device can supply frames, but has not demonstrated interactive display support."""


class Stop(Exception):
    """A fixed, non-sensitive diagnostic safe to print."""


def require(condition, reason):
    if not condition:
        raise Stop(reason)


def report(message):
    print(message, flush=True)


def phone_id():
    result = subprocess.check_output(['xcrun', 'devicectl', 'list', 'devices', '--json-output', '-'],
                                     stderr=subprocess.DEVNULL, timeout=20)
    phones = [d for d in json.loads(result)['result']['devices'] if d['hardwareProperties'].get('reality') == 'physical'
              and d['hardwareProperties'].get('deviceType') == 'iPhone']
    require(len(phones) == 1 and phones[0]['connectionProperties'].get('pairingState') == 'paired',
            'Connect exactly one paired QA iPhone')
    return phones[0]['hardwareProperties']['udid']


class Frame:
    def __init__(self, png, token, when):
        self.when, self.wall = when
        require(len(token) == 6 and token.isdecimal(), 'Invalid QA marker')
        require(len(png) <= 16 * 1024 * 1024, 'Image too large')
        with Image.open(io.BytesIO(png)) as image:
            require(image.format == 'PNG' and image.width < image.height <= 8192, 'Need portrait PNG')
            self.size = image.size
            # The label may be rendered in two OCR fragments. Independently locate the
            # unique wide blue button in the synthetic fixture, never use a static point.
            row = image.convert('RGB').resize((100, 200))
            def blue(x, y):
                r, g, b = row.getpixel((x, y))
                return b > 155 and b-r > 110 and b-g > 60
            hit = [y for y in range(28, 55) if sum(blue(x, y) for x in range(10, 90)) >= 54]
        raw = subprocess.check_output([READER, token], input=png, timeout=12, stderr=subprocess.DEVNULL)
        self.marks = {row['value']: row for row in json.loads(raw)}
        self.verified = 'MIKA' + token in self.marks or ('MIKA' in self.marks and token in self.marks)
        self.marks.pop('TESTTAP', None)
        if self.verified and 5 <= len(hit) <= 18 and max(hit)-min(hit) <= 18:
            self.marks['TESTTAP'] = dict(x=0.5, y=(min(hit)+max(hit)+1)/400)
        self.consumed = False

    def has(self, value):
        return any(value in word for word in self.marks)

    def point(self, name):
        require(self.verified and name in self.marks, 'Missing fixture control ' + name)
        item = self.marks[name]
        return item['x'], item['y']

    def consume(self):
        fresh = 0 <= time.monotonic() - self.when <= 10 and 0 <= time.time() - self.wall <= 10
        require(self.verified and not self.consumed and fresh, 'Stale or wrong screen')
        self.consumed = True


async def observe(screen, token, *expected):
    # Retry only reads while waiting for UIKit, never repeat a write.
    for _ in range(3):
        await asyncio.sleep(0.6)
        captured = time.monotonic(), time.time()
        png = (await screen.capture_screenshot())['image']
        frame = await asyncio.to_thread(Frame, png, token, captured)
        if frame.verified and all(frame.has(label) for label in expected):
            return frame
    report('Last frame matched current QA token: ' + str(frame.verified))
    raise Stop('Required screen state was not observed')


def our_ids(status, session_id, ports):
    ids = []
    for session in status['sessions']:
        connection = session['connection']
        raw = connection['options']['avcMediaStreamOptionClientSessionID']['uuid']
        if str(raw).lower() != str(session_id):
            continue
        require(int(connection['streamConfig']['DestPort']) == ports.get(connection['type']),
                'Unverified display endpoint')
        identifier = int(connection['streamConfig']['RemoteSSRC'])
        require(0 < identifier < 2**32, 'Bad display identifier')
        ids.append(identifier)
    return ids


@contextlib.asynccontextmanager
async def display_session(rsd):
    # Stop only streams belonging to this test, even in the event of a late reply.
    async with DisplayService(rsd) as display:
        before = await display.get_media_stream_server_status()
        require(before.get('sessions') == [], 'Display already in use or unknown')
        session_id = uuid.uuid4()
        identifier = 1 + secrets.randbelow(0x7ffffffe)
        transport, _ = open_media_receiver(display, (1024*1024,))
        audio, _ = open_media_receiver(display, (65536,))
        ports = {'audio': audio.port, 'video': transport.port}
        received = asyncio.Event()
        async def discard():
            while True:
                payload = await transport.recv()
                if len(payload) >= 12:
                    received.set()
        drain = asyncio.create_task(discard())
        client = None
        port = transport.port
        try:
            model = subprocess.check_output(['sysctl', '-n', 'hw.model'],text=True).strip()
            build = subprocess.check_output(['sw_vers', '-buildVersion'],text=True).strip()
            av = subprocess.check_output(['plutil','-extract','CFBundleVersion','raw',
                '/System/Library/PrivateFrameworks/AVConference.framework/Resources/Info.plist'],text=True).strip()
            client = await asyncio.create_subprocess_exec(IOS/'build/pc09/display-client/target/debug/pc09-display',
                stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
            address = rsd.service.address[0]
            service = rsd.get_service_port(DisplayService.SERVICE_NAME)
            client.stdin.write(f'[{address}]:{service} {port} {audio.port} {session_id} {identifier} {model} {build} {av}\n'.encode())
            await client.stdin.drain()
            result = (await asyncio.wait_for(client.stdout.readline(), 18)).strip().decode()
            if result.startswith('failed'):
                report('Device error tags: ' + (await client.stderr.read(240)).decode().strip())
            require(result == 'ready', 'Rust display negotiation: ' + result[:36])
            await asyncio.sleep(TOUCH_AUTH_SETTLE_SECONDS)
            status = await display.get_media_stream_server_status()
            ids = our_ids(status, session_id, ports)
            require(len(status['sessions']) == 2 and len(set(ids)) == 2 and identifier in ids,
                    'Cannot verify exclusive QA display session')
            await asyncio.wait_for(received.wait(), 4)
            require(not drain.done(), 'Display stream ended')
            report('Display session active and receiving packets')
            yield
        finally:
            try:
                status = await display.get_media_stream_server_status()
                ids = our_ids(status, session_id, ports)
                if ids:
                    require(len(ids) <= 2 and len(set(ids)) == len(ids), 'Ambiguous display ownership')
                    await asyncio.wait_for(display.stop_media_stream(stop_all=False, identifiers=ids), 6)
                remaining = await display.get_media_stream_server_status()
                require(not our_ids(remaining, session_id, ports), 'Display cleanup unconfirmed')
                report('QA display session no longer present')
            finally:
                if client is not None:
                    client.stdin.close()
                    try:
                        await asyncio.wait_for(client.wait(), 3)
                    except asyncio.TimeoutError:
                        client.terminate()
                        await client.wait()
                drain.cancel()
                with contextlib.suppress(asyncio.CancelledError, OSError):
                    await drain
                transport.close()
                audio.close()


async def gesture(hid, frame, start, end=None):
    frame.consume()
    points = (start, end or start)
    require(all(0.04 < v < 0.96 for p in points for v in p), 'Control outside test region')
    x, y = [round(v * 65535) for v in start]
    try:
        await hid.send_touchscreen(TOUCHSCREEN_STATE_CONTACT, x, y)
        if end:
            for step in range(1, 26):
                await asyncio.sleep(0.018)
                x, y = [round((a + (b-a)*step/25) * 65535) for a, b in zip(start, end)]
                await hid.send_touchscreen(TOUCHSCREEN_STATE_CONTACT, x, y)
        else:
            await asyncio.sleep(0.075)
    finally:
        await hid.send_touchscreen(TOUCHSCREEN_STATE_RELEASE, x, y)


async def display_features(rsd):
    async with DisplayService(rsd) as display:
        status = await display.get_media_stream_server_status()
        require(status.get('sessions') == [], 'Display in use or status unknown')
        support = await display.get_media_support_info()
        mask = support.get('supportedFeatures')
        require(isinstance(mask, int) and mask >= 0, 'Missing display feature mask')
        return mask


def require_input(rsd, mask):
    if not isinstance(mask, int) or mask <= 0:
        raise ReadOnly('No interactive display features available')
    try:
        require_video_stream_support(rsd)
    except DeviceVersionNotSupportedError:
        raise ReadOnly('Client does not support interactive display for this iOS version') from None


async def exercise(rsd, screen, token):
    async with display_session(rsd), UniversalHIDServiceService(rsd) as hid:
        frame = await observe(screen, token, 'TESTTAP', 'ROW001', 'TAP0')
        await gesture(hid, frame, frame.point('TESTTAP'))
        frame = await observe(screen, token, 'TAP1', 'ROW001')
        report('Tap verified once')
        await gesture(hid, frame, frame.point('ROW007'), frame.point('ROW002'))
        await asyncio.sleep(0.85)
        frame = await observe(screen, token, 'TAP1', 'TESTINPUT')
        rows = [int(x[3:]) for x in frame.marks if x.startswith('ROW')]
        require(rows and min(rows) > 1, 'Scroll unconfirmed')
        report('Scroll verified, first visible row: ' + str(min(rows)))
        await gesture(hid, frame, frame.point('TESTINPUT'))
        frame = await observe(screen, token, 'TAP1', 'EDIT')
        report('Input focus verified')


async def run(execute):
    serial = phone_id()
    async with NativeRemotedTunnel(serial=serial) as rsd:
        require(rsd.udid == serial, 'Device changed')
        async with AppServiceService(rsd) as app, ScreenCaptureService(rsd) as screen:
            apps = await app.list_apps(include_app_clips=False, include_hidden_apps=False,
                                       include_internal_apps=False, include_default_apps=False)
            require({SOURCE, DEST}.issubset({a['bundleIdentifier'] for a in apps if a.get('isDeveloperApp')}),
                    'Both local QA apps must be installed')
            report('Both QA app identifiers found via CoreDevice')
            token = ''.join(secrets.choice('23456789') for _ in range(6))
            other = str((int(token[0]) - 2 + 3) % 8 + 2) + token[1:]
            await app.launch_application(SOURCE, kill_existing=True, environment={'MIKA_QA_NONCE': other})
            await asyncio.sleep(1.2)
            await observe(screen, other, 'ROW001')
            report('First app marker verified')
            await app.launch_application(DEST, kill_existing=True, environment={'MIKA_QA_NONCE': token})
            await asyncio.sleep(1.2)
            frame = await observe(screen, token, 'ROW001', 'TESTTAP')
            report(f'Fresh PC09 screenshot {frame.size}, nonce verified')
            mask = await display_features(rsd)
            report('CoreDevice supportedFeatures=' + str(mask) + ', active display sessions=0')
            if execute:
                require_input(rsd, mask)
                await exercise(rsd, screen, token)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exercise', action='store_true', help='Allow QA fixture gestures after screen validation')
    args = parser.parse_args()
    logging.disable(logging.CRITICAL)
    try:
        asyncio.run(asyncio.wait_for(run(args.exercise), 100))
    except ReadOnly as exc:
        report('READ_ONLY: ' + str(exc) + '. No gestures, typing or clipboard operations dispatched.')
        raise SystemExit(3) from None
    except Stop as exc:
        raise SystemExit(str(exc)) from None
    except Exception as exc:
        import traceback
        frames = [entry.lineno for entry in traceback.extract_tb(exc.__traceback__) if entry.filename == __file__]
        raise SystemExit(f'QA validation stopped: {type(exc).__name__} at {frames}. No action retry.') from None
