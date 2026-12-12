"""Exercise the bundled service with a temporary repository on loopback, never a user's files."""
import http.client
import json
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
from zipfile import ZipFile


def check(service, temp):
    root = temp / 'demo'
    root.mkdir()
    subprocess.run(['git', 'init', '-q', str(root)], check=True)
    (root / 'demo.txt').write_text('demo\n')
    config = temp / 'config.json'
    config.write_text(json.dumps(dict(host='127.0.0.1', port=0, roots=[str(root)])))
    with subprocess.Popen([sys.executable, '-I', str(service), '--config', str(config), '--control'],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as process:
        def event(kind):
            for line in process.stdout:
                value = json.loads(line)
                if value['type'] == 'error':
                    raise RuntimeError(value['message'])
                if value['type'] == kind:
                    return value
            raise RuntimeError('No event: ' + kind)

        def send(cmd, **fields):
            process.stdin.write(json.dumps(dict(cmd=cmd, **fields)) + '\n')
            process.stdin.flush()

        def api(route, data=None, status=200):
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
            context.check_hostname = False
            context.load_verify_locations(cafile=str(temp / 'cert.pem'))
            client = http.client.HTTPSConnection('127.0.0.1', port, context=context, timeout=10)
            client.request('GET' if data is None else 'POST', '/v1/' + route,
                           body=None if data is None else json.dumps(data),
                           headers={'Authorization': 'Bearer ' + token})
            response = client.getresponse()
            payload = json.loads(response.read())
            client.close()
            assert response.status == status, (route, response.status)
            return payload

        try:
            port = event('ready')['port']
            assert event('devices')['devices'] == []
            send('code')
            token = ''
            token = api('pair', dict(code=event('code')['code'], name='Demo'))['token']
            device = event('devices')['devices'][0]
            assert not device['writable']
            repo = 'repositories/' + api('repositories')[0]['id']
            assert api(repo)['revision'] is None
            api(repo + '/operations', dict(action='stage', path='demo.txt'), 403)
            send('permission', id=device['id'], enabled=True)
            assert event('devices')['devices'][0]['writable']
            api(repo + '/operations', dict(action='stage', path='demo.txt', revision=api(repo)['revision']))
            assert api(repo)['files'][0]['kind'] == 'staged'
            send('remove', id=device['id'])
            assert event('devices')['devices'] == []
            api(repo, status=401)
        finally:
            process.stdin.close()
            process.wait(timeout=10)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        temp = Path(directory)
        service = temp / 'branchpocket.py'
        with ZipFile('build/BranchPocket-Mac.zip') as archive:
            service.write_bytes(archive.read('BranchPocket.app/Contents/Resources/branchpocket.py'))
        assert service.read_bytes() == Path('server/branchpocket.py').read_bytes()
        check(service, temp)
        print('Packaged service OK: TLS, pairing, read-only, grant, stage, revoke, shutdown')
