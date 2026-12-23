#!/usr/bin/env python3
"""Verify that the public WanDot archive contains no phone research products."""
import argparse
import plistlib
import subprocess
from pathlib import Path


FORBIDDEN = ('PhoneResearch', 'PhoneRunner', 'PhoneCoreNotices', 'dsh-phone-core:', 'MIKA_QA_NONCE',
             'CoreDeviceProbe', 'pc09fixture', 'pc09origin', 'pc11start', 'pc11board', 'wandot-pc11-',
             '豌豆单机', '单机清单', '--connected-control', '--xc-control', 'DSH_PHONE_READY_V1:',
             'DSH_PHONE_RUN_ID', '--mika-rp', 'rp-offer.json', 'rp-status.json', 'mika_usb_pair',
             'MIKA_MAC_USB_RUN', 'MacPhoneControlTests', 'mika-usb-', '.research.macusb', 'mika_local_rp_greeting', '--rp-greeting-only', 'rp-greeting.json',
             'PairEnvelope', 'PairDiscovery', '_remotepairing._tcp', 'StandaloneReceipt', 'PhoneSelfRunner', 'dsh_phone_', 'LocalDevVPN',
             'LSApplicationWorkspace', 'openApplicationWithBundleID:', 'XCSynthesizedEventRecord',
             'XCPointerEventPath', 'XCTest.framework', 'XCUIAutomation.framework', 'RpPairingFile')


def check(archive, unsigned):
    app = archive / 'Products/Applications/WanDot.app'
    issues = []
    for bundle in [app, *app.rglob('*.appex')]:
        info = plistlib.loads((bundle / 'Info.plist').read_bytes())
        if not (bundle / info['CFBundleExecutable']).is_file():
            issues.append('Missing executable in ' + bundle.name)
        if not unsigned:
            subprocess.run(['codesign', '--verify', '--strict', str(bundle)], check=True)
            raw = subprocess.check_output(['codesign', '-d', '--entitlements', ':-', str(bundle)], stderr=subprocess.DEVNULL)
            for key, value in (plistlib.loads(raw) if raw else {}).items():
                if value and (key.startswith(('com.apple.private.', 'com.apple.developer.networking.')) or key == 'get-task-allow'):
                    issues.append(f'{bundle.name}: unexpected entitlement {key}')
    for path in app.rglob('*'):
        rel = str(path.relative_to(app))
        if path.suffix in ('.xctest', '.xctestrun', '.xctestplan') or any(word in rel for word in FORBIDDEN):
            issues.append(rel)
        if path.is_file():
            data = path.read_bytes()
            for word in FORBIDDEN:
                if word.encode() in data:
                    issues.append(f'{rel}: {word}')
    return issues


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('--unsigned', action='store_true', help='local build only, skip signing and entitlement checks')
    args = parser.parse_args()
    findings = check(args.archive, args.unsigned)
    if findings:
        raise SystemExit('\n'.join(findings))
    print('PASS: public bundle isolation.' + (' Signing and entitlements NOT checked.' if args.unsigned else ' Signatures and entitlements checked.'))
