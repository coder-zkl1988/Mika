#!/usr/bin/env python3
"""Read-only Xcode preflight for PC-07. No raw device records, credentials or identifiers in logs."""
import argparse
import json
import subprocess


def query(*args):
    try:
        run = subprocess.run(['xcrun', 'devicectl', *args, '--timeout', '10', '--json-output', '-'],
                             capture_output=True, timeout=15, check=False)
        if run.returncode == 0:
            return json.loads(run.stdout).get('result')
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return None


def summarize(devices, probe=None):
    status = []
    for device in devices:
        hw = device['hardwareProperties']
        if hw.get('reality') != 'physical' or hw.get('deviceType') != 'iPhone':
            continue
        connection = device['connectionProperties']
        tunnel = connection.get('tunnelState') == 'connected'
        paired = connection.get('pairingState') == 'paired'
        row = {'pairedWithMac': paired,
               'developerMode': device['deviceProperties'].get('developerModeStatus') == 'enabled',
               'tunnelAtInventory': tunnel, 'connectedToMac': tunnel,
               'unlocked': None, 'ddiUsable': None}
        # Xcode starts the tunnel on demand. A stale listing cannot prove reachability.
        if probe and paired:
            lock = probe('device', 'info', 'lockState', '--device', device['identifier'])
            row['connectedToMac'] = bool(lock and 'passcodeRequired' in lock)
            if row['connectedToMac']:
                row['unlocked'] = lock['passcodeRequired'] is False and lock.get('unlockedSinceBoot') is True
            if row['unlocked'] and row['developerMode']:
                info = probe('device', 'info', 'ddiServices', '--device', device['identifier']) or {}
                row['ddiUsable'] = info.get('ddiMetadata', {}).get('isUsable') is True
        status.append(row)
    return status


def ready(phone, probe):
    return (phone['pairedWithMac'] and phone['developerMode'] and phone['connectedToMac']
            and (not probe or (phone['unlocked'] and phone['ddiUsable'])))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--probe', action='store_true', help='Check paired iPhone lock state and DDI services directly')
    args = parser.parse_args()
    inventory = query('list', 'devices')
    if inventory is None:
        raise SystemExit('Xcode device inventory unavailable.')
    phones = summarize(inventory['devices'], query if args.probe else None)
    print(json.dumps({'physicalPhones': phones, 'screen': 'untested', 'input': 'untested',
                      'developerCertificateTrust': 'untested', 'standalone': 'untested'}))
    if not any(ready(phone, args.probe) for phone in phones):
        raise SystemExit('No confirmed ready iPhone. Check pairing, unlock and developer services.' if args.probe
                         else 'No active developer tunnel in inventory. Run with --probe to verify reachability.')
