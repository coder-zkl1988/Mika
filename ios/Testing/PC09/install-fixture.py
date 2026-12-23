#!/usr/bin/env python3
"""Sign and install a private test destination with the existing QA development profile."""
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

IOS = Path(__file__).resolve().parents[2]
QA = IOS / 'build/pc09/derived/Build/Products/Debug-iphoneos/WanDot.app'
TARGETS = ('com.hiyoung.harness.ios.pc09origin', 'com.hiyoung.harness.ios.pc09fixture')


def output(*command):
    return subprocess.check_output(command, stderr=subprocess.DEVNULL, timeout=45)


def main():
    devices = json.loads(output('xcrun', 'devicectl', 'list', 'devices', '--json-output', '-'))['result']['devices']
    phones = [d for d in devices if d['hardwareProperties'].get('reality') == 'physical'
              and d['hardwareProperties'].get('deviceType') == 'iPhone']
    if len(phones) != 1:
        raise SystemExit('Connect exactly one QA phone.')
    phone = phones[0]
    profile = QA / 'embedded.mobileprovision'
    app_id = plistlib.loads((QA / 'Info.plist').read_bytes())['CFBundleIdentifier']
    if app_id != 'com.hiyoung.harness.ios.phoneqa':
        raise SystemExit('Expected a signed .phoneqa build')
    output('codesign', '--verify', '--deep', QA)
    record = plistlib.loads(output('security', 'cms', '-D', '-i', profile))
    key = record['ApplicationIdentifierPrefix'][0]
    if (record['Entitlements']['application-identifier'] != key + '.*'
            or not record['Entitlements'].get('get-task-allow')
            or phone['hardwareProperties']['udid'] not in record['ProvisionedDevices']):
        raise SystemExit('This fixture requires a wildcard development profile for the selected device')
    with tempfile.TemporaryDirectory(dir=IOS / 'build/pc09') as temp:
        root = Path(temp)
        output('codesign', '-d', '--extract-certificates=' + str(root / 'cert'), QA)
        certificate = (root / 'cert0').read_bytes()
        if certificate not in record['DeveloperCertificates']:
            raise SystemExit('Unexpected signing identity')
        app = root / 'PC09Fixture.app'
        app.mkdir()
        info = {'CFBundleName': 'PC09 Fixture', 'CFBundleExecutable': 'Fixture',
                'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1', 'CFBundleShortVersionString': '1.0',
                'MinimumOSVersion': '17.0', 'UIDeviceFamily': [1], 'CFBundleSupportedPlatforms': ['iPhoneOS'],
                'LSRequiresIPhoneOS': True, 'UILaunchScreen': {}, 'UIUserInterfaceStyle': 'Light',
                'UISupportedInterfaceOrientations': ['UIInterfaceOrientationPortrait']}
        shutil.copyfile(profile, app / 'embedded.mobileprovision')
        sdk = output('xcrun', '--sdk', 'iphoneos', '--show-sdk-path').decode().strip()
        subprocess.run(['xcrun','--sdk','iphoneos','swiftc','-parse-as-library','-sdk',sdk,'-target','arm64-apple-ios17.0',
                        Path(__file__).with_name('Fixture.swift'), '-o', app/'Fixture'], check=True)
        for target in TARGETS:
            info['CFBundleIdentifier'] = target
            info['CFBundleName'] = 'PC09 Origin' if target.endswith('origin') else 'PC09 Fixture'
            (app / 'Info.plist').write_bytes(plistlib.dumps(info))
            entitlements = root / 'fixture.entitlements'
            entitlements.write_bytes(plistlib.dumps({'application-identifier': key + '.' + target,
                                  'com.apple.developer.team-identifier': record['TeamIdentifier'][0]}))
            output('codesign', '--force', '--sign', hashlib.sha1(certificate).hexdigest(), '--entitlements', entitlements, app)
            output('codesign', '--verify', '--strict', app)
            result = json.loads(output('xcrun', 'devicectl', 'device', 'install', 'app', '--device', phone['identifier'],
                                      app, '--json-output', '-'))
            if result['info']['outcome'] != 'success':
                raise SystemExit('Fixture installation failed')
            print('Installed', info['CFBundleName'])



if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as exc:
        raise SystemExit(f'{Path(exc.cmd[0]).name} failed with status {exc.returncode}') from None
