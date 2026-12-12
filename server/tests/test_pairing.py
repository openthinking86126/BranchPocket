import http.client
import json
from pathlib import Path
import ssl
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from branchpocket import make_server


class PairingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name) / 'state'
        base.mkdir()
        config = base / 'config.json'
        config.write_text(json.dumps(dict(host='127.0.0.1', port=0, roots=[self.temp.name], name='测试 Mac')))
        self.events = []
        self.server = make_server(config, on_change=self.events.append)  # creates the certificate
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.temp.cleanup()

    def request(self, method, path, body=None, token=None):
        context = ssl._create_unverified_context()  # The app pins the certificate instead.
        connection = http.client.HTTPSConnection('127.0.0.1', self.server.server_address[1], context=context)
        headers = {'Authorization': 'Bearer ' + token} if token else {}
        data = json.dumps(body).encode() if body is not None else None
        if data:
            headers['Content-Type'] = 'application/json'
        connection.request(method, path, data, headers)
        response = connection.getresponse()
        return response.status, json.loads(response.read())

    def test_code_pairs_once_and_removal_revokes(self):
        self.assertEqual(self.request('POST', '/v1/pair', {'code': '000000', 'name': 'x'})[0], 403)  # no code yet
        code = self.server.devices.new_code()['code']
        status, reply = self.request('POST', '/v1/pair', {'code': code, 'name': 'iPhone'})
        self.assertEqual((status, reply['name']), (200, '测试 Mac'))
        token = reply['token']
        self.assertEqual(self.request('GET', '/v1/health', token=token)[0], 200)
        self.assertEqual(self.request('POST', '/v1/pair', {'code': code, 'name': 'again'})[0], 403)  # single use
        self.assertNotIn(token, (Path(self.temp.name) / 'state/devices.json').read_text())  # hash only
        self.server.devices.remove(self.server.devices.public()[0]['id'])
        self.assertEqual(self.request('GET', '/v1/health', token=token)[0], 401)
        self.assertEqual(self.events[-1], dict(type='devices', devices=[]))

    def test_five_wrong_codes_void_it(self):
        code = self.server.devices.new_code()['code']
        wrong = '%06d' % ((int(code) + 1) % 1000000)
        for _ in range(5):
            self.assertEqual(self.request('POST', '/v1/pair', {'code': wrong, 'name': 'x'})[0], 403)
        self.assertEqual(self.request('POST', '/v1/pair', {'code': code, 'name': 'x'})[0], 403)
        self.assertIn(dict(type='codeEnded'), self.events)


if __name__ == '__main__':
    unittest.main()
