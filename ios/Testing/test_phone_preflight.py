import runpy
import unittest
from pathlib import Path

preflight = runpy.run_path(str(Path(__file__).with_name('phone-preflight.py')))


class PhonePreflight(unittest.TestCase):
    def setUp(self):
        self.device = {'hardwareProperties': {'reality': 'physical', 'deviceType': 'iPhone'},
                       'connectionProperties': {'pairingState': 'paired', 'tunnelState': 'disconnected'},
                       'deviceProperties': {'developerModeStatus': 'enabled'}, 'identifier': 'private-device-id'}
        self.info = {'lockState': {'passcodeRequired': False, 'unlockedSinceBoot': True},
                     'ddiServices': {'ddiMetadata': {'isUsable': True}}}

    def ready(self):
        row, = preflight['summarize']([self.device], lambda *args: self.info.get(args[2]))
        self.assertNotIn(self.device['identifier'], str(row))
        return preflight['ready'](row, True)

    def test_idle_tunnel_and_live_phone(self):
        self.assertTrue(self.ready())

    def test_stale_connected_inventory(self):
        self.device['connectionProperties']['tunnelState'] = 'connected'
        self.info.clear()
        self.assertFalse(self.ready())

    def test_locked_or_no_ddi(self):
        self.info['lockState']['passcodeRequired'] = True
        self.assertFalse(self.ready())
        self.info['lockState']['passcodeRequired'] = False
        self.info['ddiServices'] = {}
        self.assertFalse(self.ready())

    def test_never_probe_unpaired_or_simulated(self):
        self.device['connectionProperties']['pairingState'] = 'unpaired'
        rows = preflight['summarize']([self.device], self.fail)
        self.assertFalse(preflight['ready'](rows[0], True))
        self.device['hardwareProperties']['reality'] = 'simulated'
        self.assertEqual(preflight['summarize']([self.device], self.fail), [])


if __name__ == '__main__':
    unittest.main()
