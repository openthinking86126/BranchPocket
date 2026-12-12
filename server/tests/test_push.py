import http.client
import json
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from branchpocket import QUIET, Watcher, make_server

APNS = 'ab' * 32


class PushTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name).resolve()
        root = base / 'projects'
        self.repo = root / 'app'
        self.repo.mkdir(parents=True)
        for args in (('init', '-b', 'main'), ('config', 'user.name', 'T'), ('config', 'user.email', 't@example.invalid'),
                     ('commit', '--allow-empty', '-m', 'first')):
            subprocess.run(['git', '-C', str(self.repo), *args], check=True, capture_output=True)
        (base / 'config.json').write_text(json.dumps(dict(host='127.0.0.1', port=0, roots=[str(root)])))
        self.events = []
        self.server = make_server(base / 'config.json', ('127.0.0.1', 0), self.events.append)
        self.server.devices.new_code()
        self.token = self.server.devices.pair(self.server.devices.code, 'phone')
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def post(self, route, body):
        client = http.client.HTTPSConnection('localhost', self.server.server_port,
                                             context=ssl._create_unverified_context(), timeout=10)
        client.request('POST', route, body=json.dumps(body), headers={'Authorization': 'Bearer ' + self.token})
        response = client.getresponse()
        result = response.status, json.loads(response.read())
        client.close()
        return result

    def test_register_and_clear_token(self):
        self.assertEqual(self.post('/v1/push', {'token': 'nothex', 'environment': 'sandbox'})[0], 400)
        self.assertEqual(self.post('/v1/push', {'token': APNS, 'environment': 'sandbox'}), (200, {'configured': False}))
        self.assertEqual(self.server.devices.push_targets(), [dict(token=APNS, environment='sandbox')])
        self.assertTrue(self.server.devices.public()[0]['push'])
        self.server.devices.drop_push(APNS)
        self.assertEqual(self.server.devices.push_targets(), [])
        self.post('/v1/push', {'token': APNS, 'environment': 'production'})
        self.assertEqual(self.post('/v1/push', {'token': ''})[0], 200)
        self.assertEqual(self.server.devices.push_targets(), [])

    def test_notifies_once_changes_settle(self):
        watcher = self.server.watcher
        self.assertEqual(watcher.check(now=0), [])                      # baseline
        (self.repo / 'a.txt').write_text('agent output\n')
        self.assertEqual(watcher.check(now=10), [])                     # just changed
        self.assertEqual(watcher.check(now=10 + QUIET - 1), [])         # not quiet long enough
        ready = watcher.check(now=10 + QUIET)
        self.assertEqual([(r[1], r[2], r[3]) for r in ready], [('app', 1, 0)])
        self.assertEqual(watcher.check(now=10 + 3 * QUIET), [])         # only once

        message = Watcher.message(ready)
        self.assertEqual(message['url'], 'branchpocket://repository/' + ready[0][0])
        self.assertIn('1 个文件待提交', message['body'])

        watcher.send(message)                                           # no phone registered: nothing sent
        self.assertFalse(any(e['type'] == 'push' for e in self.events))
        self.server.devices.set_push(self.token, dict(token=APNS, environment='sandbox'))
        watcher.send(message)
        self.assertEqual(self.events[-1]['targets'], [dict(token=APNS, environment='sandbox')])

    def test_phone_operations_are_not_notified(self):
        watcher = self.server.watcher
        watcher.check(now=0)
        (self.repo / 'a.txt').write_text('x\n')
        watcher.check(now=1)
        identity = next(iter(watcher.seen))
        watcher.forget(identity)                                        # what a phone operation does
        watcher.check(now=2)
        self.assertEqual(watcher.check(now=2 + QUIET), [])


if __name__ == '__main__':
    unittest.main()
