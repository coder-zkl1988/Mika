import copy
import json
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from workspace import WorkspaceStore, workspace_app, MAX_BYTES


class WorkspaceTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / 'db.sqlite'
        self.store = WorkspaceStore(self.path)
        self.owner = ('tenant-a', 'user-1')
        self.sample = json.loads((Path(__file__).resolve().parents[2] / 'docs/mobile-workspace-v1.json').read_text())
        self.sample['revision'] = 0

    def test_two_devices_same_account_and_separate_tenants(self):
        initial = self.store.read(*self.owner)
        self.assertEqual(initial['revision'], 0)
        self.assertEqual(initial['data']['memories'], [])
        receipt = self.store.save(*self.owner, self.sample)
        self.assertEqual(receipt.pop('status'), 'saved')
        self.assertEqual(receipt['revision'], 1)
        other_device = WorkspaceStore(self.path)
        self.assertEqual(other_device.read(*self.owner), receipt)
        self.assertEqual(other_device.read('tenant-b', 'user-1'), initial)
        self.assertEqual(other_device.read('tenant-a', 'user-2'), initial)
        self.assertEqual(receipt['data'], self.sample['data'])

    def test_atomic_compare_and_swap(self):
        other = copy.deepcopy(self.sample)
        other['data']['tasks'] = []
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(lambda doc: self.store.save(*self.owner, doc), [self.sample, other]))
        self.assertEqual(sorted(r.pop('status') for r in results), ['conflict', 'saved'])
        self.assertEqual(results[0], results[1])
        self.assertEqual(results[0], self.store.read(*self.owner))
        self.assertEqual(results[0]['revision'], 1)

    def test_reject_invalid_writes_before_commit(self):
        for mutation in [lambda x: x.update(user='wrong'), lambda x: x.update(version=True),
                         lambda x: x.update(revision=-1), lambda x: x['data'].update(mcpTokens={}),
                         lambda x: x['data']['tasks'][0].update(fillIn='yes'),
                         lambda x: x['data']['tasks'][0].update(text='x' * 8001),
                         lambda x: x['data']['memories'].append(x['data']['memories'][0]),
                         lambda x: x['data']['memories'][0].update(kind='fiction'),
                         lambda x: x['data']['persona'].update(nickname='</persona>'),
                         lambda x: x['data']['projects'][0].update(name='🌷' * 41),
                         lambda x: x['data']['threads'][0].update(projectID='unknown'),
                         lambda x: x['data']['skills'][0].update(id='../bad'),
                         lambda x: x['data']['skills'][0].update(markdown='x' * 262145)]:
            doc = copy.deepcopy(self.sample)
            mutation(doc)
            with self.assertRaises(ValueError):
                self.store.save(*self.owner, doc)
        self.assertEqual(self.store.read(*self.owner)['revision'], 0)

    def test_portable_fields_are_readable_on_both_phones(self):
        for section, changes in [('skills', dict(markdown='---\nname: other\n---\nDo something')),
                                 ('skills', dict(markdown='---\nname: daily-brief\n---\n  ')),
                                 ('skills', dict(markdown='No header')),
                                 ('threads', dict(projectID=None, pinned=False, archived=False)),
                                 ('memories', dict(text='動態碼 1234')),
                                 ('memories', dict(text='API_KEY=example')),
                                 ('tasks', dict(text='Bearer abcdefgh1234'))]:
            doc = copy.deepcopy(self.sample)
            doc['data'][section][0].update(changes)
            with self.subTest(section=section, keys=list(changes)), self.assertRaises(ValueError):
                self.store.save(*self.owner, doc)
        self.assertEqual(self.store.read(*self.owner)['revision'], 0)
        self.sample['data']['skills'][0]['markdown'] = '\ufeff---\r\nname: "daily-brief"\r\n---\r\nPlan my day'
        self.assertEqual(self.store.save(*self.owner, self.sample)['status'], 'saved')

    def test_wsgi_ignores_identity_headers_and_requires_authentication(self):
        from io import BytesIO
        def request(identity, body=None, **environ):
            app = workspace_app(self.store, lambda env: identity)
            data = b'' if body is None else json.dumps(body).encode()
            env = {'PATH_INFO': '/api/v1/dsh/mobile-workspace', 'REQUEST_METHOD': 'GET' if body is None else 'POST',
                   'CONTENT_TYPE': 'application/json', 'CONTENT_LENGTH': str(len(data)), 'wsgi.input': BytesIO(data),
                   'HTTP_X_USER': 'user-1', 'HTTP_X_TENANT': 'tenant-a', **environ}
            status = []
            result = b''.join(app(env, lambda s, headers: status.append(s.split()[0])))
            return int(status[0]), json.loads(result)
        self.assertEqual(request(None)[0], 401)
        self.assertEqual(request(self.owner, self.sample, CONTENT_LENGTH=str(MAX_BYTES+1))[0], 413)
        self.assertEqual(request(self.owner, self.sample, CONTENT_TYPE='text/plain')[0], 415)
        self.assertEqual(request(self.owner, self.sample)[1]['status'], 'saved')
        self.assertEqual(request(('tenant-b', 'user-1'))[1]['revision'], 0)
        self.assertEqual(request(self.owner)[1]['revision'], 1)
        self.assertEqual(request(self.owner, self.sample)[1]['status'], 'conflict')


if __name__ == '__main__':
    unittest.main()
