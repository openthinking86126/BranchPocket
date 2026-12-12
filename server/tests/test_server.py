import http.client
import json
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch
from urllib.parse import quote, urlencode

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from branchpocket import Repositories, make_server, normalize_remote


class ServerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.base = Path(cls.temp.name)
        cls.root = cls.base / 'projects'
        cls.repo = cls.root / '中文 project'
        cls.repo.mkdir(parents=True)
        cls.run_git('init', '-b', 'main')
        cls.run_git('config', 'user.name', 'Test User')
        cls.run_git('config', 'user.email', 'test@example.invalid')
        (cls.repo / 'a.txt').write_text('original\n')
        cls.run_git('add', '.')
        cls.run_git('commit', '-m', 'initial')
        (cls.repo / 'a.txt').write_text('staged\n')
        cls.run_git('add', '.')
        (cls.repo / 'a.txt').write_text('unstaged\n')
        (cls.repo / 'untracked.txt').write_text('private new file\n')
        cls.config_dir = cls.base / 'credentials'
        cls.config_dir.mkdir()
        config_path = cls.config_dir / 'config.json'
        config_path.write_text(json.dumps(dict(host='127.0.0.1', port=0, roots=[str(cls.root)])))
        cls.server = make_server(config_path, ('127.0.0.1', 0))
        cls.server.devices.new_code()
        cls.token = cls.server.devices.pair(cls.server.devices.code, 'test')
        cls.server.devices.set_writable(cls.server.devices.public()[0]['id'], True)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()
        cls.temp.cleanup()

    @classmethod
    def run_git(cls, *args, repo=None):
        return subprocess.run(['git', '-C', str(repo or cls.repo), *args], check=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout

    def request(self, route, token=None, method='GET', body=None):
        context = ssl._create_unverified_context()  # The app pins the certificate instead.
        client = http.client.HTTPSConnection('localhost', self.server.server_port, context=context, timeout=10)
        client.request(method, route, body=body,
                       headers={'Authorization': 'Bearer ' + (self.token if token is None else token)})
        response = client.getresponse()
        data = response.read()
        code = response.status
        client.close()
        return code, json.loads(data) if code != 501 else None

    def test_cold_cache_then_ttl(self):
        r = Repositories([self.root])
        with patch('branchpocket.time.monotonic', return_value=0), patch.object(r, 'scan', wraps=r.scan) as scan:
            self.assertTrue(r.discover())
            self.assertTrue(r.discover())
            self.assertEqual(scan.call_count, 1)
            with patch('branchpocket.time.monotonic', return_value=31):
                self.assertTrue(r.discover())
                self.assertEqual(scan.call_count, 2)

    def test_read_only_permissions_and_revocation(self):
        devices = self.server.devices
        guest = devices.pair(devices.new_code()['code'], 'guest')
        identity = devices.public()[-1]['id']
        route = '/v1/repositories/' + self.request('/v1/repositories', guest)[1][0]['id']
        self.assertIsNone(self.request(route, guest)[1]['revision'])
        for path, method in [(route+'/operations','POST'), (route+'/ai/execute','POST'), ('/v1/groups','PUT')]:
            self.assertEqual(self.request(path, guest, method, '{}')[0], 403)
        devices.set_writable(identity, True)
        self.assertTrue(self.request(route, guest)[1]['revision'])
        devices.set_writable(identity, False)
        self.assertFalse(self.request(route, guest)[1]['writable'])
        devices.remove(identity)
        self.assertEqual(self.request(route, guest)[0], 401)

    def test_authentication_and_health(self):
        self.assertEqual(self.request('/v1/health', token='wrong')[0], 401)
        self.assertEqual(self.request('/v1/health')[1]['status'], 'ok')

    def test_scan_depth_exclusions_links_and_overlapping_roots(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            names = ['项目', '项目/nested', '项目/nested/deeper', '.hidden/repo',
                     'node_modules/repo', 'build/repo', 'plain/child', 'broken', 'linked-marker']
            for name in names:
                (root / name / '.git').mkdir(parents=True)
            (root / 'alias').symlink_to(root / '项目', target_is_directory=True)
            (root / 'linked-marker/.git').rmdir()
            (root / 'linked-marker/.git').symlink_to(root / '项目/.git', target_is_directory=True)
            (root / 'broken/.git').rmdir()
            (root / 'broken/.git').write_text('gitdir: ../missing')
            r = Repositories([root, root / '项目', root / 'absent'], max_depth=1)
            found = r.scan()
            self.assertEqual({path for path, _ in found.values()}, {root / '项目', root / '项目/nested'})
            self.assertTrue(all(owner == root / '项目' for _, owner in found.values()))
            single = Repositories([root], max_depth=2).scan()
            self.assertEqual({path for path, _ in single.values()},
                             {root / '项目', root / '项目/nested', root / 'plain/child'})

    def test_list_refresh_discovers_new_repos_and_external_changes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            repositories = Repositories([root])
            self.assertEqual(repositories.list(), [])
            repo = root / 'new'
            repo.mkdir()
            self.run_git('init', '-b', 'main', repo=repo)
            first = repositories.list()
            self.assertEqual(len(first), 1)
            self.assertEqual(first[0]['changes'], 0)
            (repo / 'new.txt').write_text('external edit')
            second = repositories.list()
            self.assertEqual(second[0]['id'], first[0]['id'])
            self.assertEqual(second[0]['changes'], 1)
            self.run_git('add', '.', repo=repo)
            self.assertEqual(repositories.list()[0]['changes'], 1)

    def test_overview_has_no_git_work_and_summary_matches_legacy(self):
        with patch('branchpocket.git', side_effect=AssertionError('Overview must not invoke Git')):
            code, overview = self.request('/v1/repositories?view=overview')
        self.assertEqual(code, 200)
        self.assertTrue(all(item['summaryState'] == 'pending' and 'changes' not in item for item in overview))
        identity = next(item['id'] for item in overview if item['path'] == str(self.repo.resolve()))
        route = '/v1/repositories?view=summary&ids=' + identity
        code, summary = self.request(route)
        self.assertEqual(code, 200)
        self.assertEqual(len(summary), 1)
        self.assertEqual(summary[0].pop('summaryState'), 'ready')
        legacy = next(item for item in self.request('/v1/repositories')[1] if item['id'] == identity)
        self.assertEqual(summary[0], legacy)
        for query in ['view=unknown', 'view=summary', 'view=summary&ids=../../x',
                      'view=summary&ids=' + ','.join([identity] * 33), 'view=overview&view=full']:
            self.assertEqual(self.request('/v1/repositories?' + query)[0], 400)

    def repo_id(self):
        code, items = self.request('/v1/repositories')
        self.assertEqual(code, 200)
        item = next(item for item in items if item['name'] == self.repo.name)
        self.assertEqual((item['branch'], item['changes'], item['lastCommitSubject']), ('main', 2, 'initial'))
        return '/v1/repositories/' + quote(item['id'])

    def test_repository_and_changes_over_verified_tls(self):
        base = self.repo_id()
        before = self.run_git('status', '--porcelain=v1')
        code, detail = self.request(base)
        self.assertEqual(code, 200)
        self.assertEqual(detail['branch'], 'main')
        self.assertEqual([b['name'] for b in detail['branches'] if b['current']], ['main'])
        self.assertEqual([c['subject'] for c in detail['commits']], ['initial'])
        files = {(f['kind'], f['path']): f for f in detail['files']}
        self.assertEqual(set(files), {('staged', 'a.txt'), ('unstaged', 'a.txt'), ('untracked', 'untracked.txt')})
        self.assertEqual((files['staged', 'a.txt']['additions'], files['staged', 'a.txt']['deletions']), (1, 1))
        self.assertIn('+staged', self.request(base + '/diff?path=a.txt&staged=1')[1]['diff'])
        self.assertIn('+unstaged', self.request(base + '/diff?path=a.txt')[1]['diff'])
        self.assertEqual(before, self.run_git('status', '--porcelain=v1'))

    def test_commit_detail_and_diff(self):
        base = self.repo_id()
        sha = self.request(base)[1]['commits'][0]['hash']
        code, commit = self.request(base + '/commits/' + sha[:7])
        self.assertEqual((code, commit['hash'], commit['message']), (200, sha, 'initial'))
        self.assertEqual([(f['path'], f['status'], f['additions']) for f in commit['files']], [('a.txt', 'A', 1)])
        diff = self.request(base + '/diff?' + urlencode({'path': 'a.txt', 'commit': sha}))[1]['diff']
        self.assertIn('+original', diff)

    def test_invalid_commit_and_paths(self):
        base = self.repo_id()
        self.assertEqual(self.request(base + '/commits/HEAD')[0], 404)
        self.assertEqual(self.request(base + '/commits/0000000')[0], 404)
        self.assertEqual(self.request(base + '/diff?commit=--output%3Dx&path=a.txt')[0], 404)
        self.assertEqual(self.request(base + '/diff')[0], 400)
        self.assertEqual(self.request(base + '/diff?path=%00')[0], 400)
        # Literal pathspecs: '*' is a file name, not a glob; paths outside the repo fail.
        self.assertEqual(self.request(base + '/diff?path=*')[1]['diff'], '')
        self.assertEqual(self.request(base + '/diff?path=../../etc/passwd')[0], 503)

    def test_stalled_client_does_not_block_others(self):
        with socket.create_connection(('localhost', self.server.server_port)):
            self.assertEqual(self.request('/v1/health')[0], 200)

    def test_unknown_path_and_write_rejected(self):
        self.assertEqual(self.request('/v1/repositories/..%2f..%2fetc')[0], 404)
        self.assertEqual(self.request('/v1/repositories/a/b')[0], 404)
        self.assertEqual(self.request('/v1/health', method='POST')[0], 404)

    def test_branch_management_over_tls(self):
        with tempfile.TemporaryDirectory(dir=self.root) as directory, tempfile.TemporaryDirectory() as remote_dir:
            repo = Path(directory).resolve()
            self.run_git('init', '-b', 'main', repo=repo)
            self.run_git('config', 'user.name', 'Branch Test', repo=repo)
            self.run_git('config', 'user.email', 'branch@example.invalid', repo=repo)
            (repo / 'a.txt').write_text('first')
            self.run_git('add', '.', repo=repo)
            self.run_git('commit', '-m', 'first', repo=repo)
            first = self.run_git('rev-parse', 'HEAD', repo=repo).decode().strip()
            (repo / 'a.txt').write_text('second')
            self.run_git('commit', '-am', 'second', repo=repo)
            identity = next(i['id'] for i in self.request('/v1/repositories')[1] if i['path'] == str(repo))
            route = '/v1/repositories/' + identity

            def op(action, branch='main', **fields):
                body = dict(action=action, branch=branch, revision=self.request(route)[1]['revision'], **fields)
                return self.request(route + '/operations', method='POST', body=json.dumps(body))

            self.assertTrue(self.request(route)[1]['branchOperations'])
            self.assertEqual(op('createBranch', branch='feature/test', start=first, checkout=False)[0], 200)
            self.assertEqual(self.run_git('rev-parse', 'feature/test', repo=repo).decode().strip(), first)
            self.assertEqual(self.run_git('branch', '--show-current', repo=repo).strip(), b'main')
            self.assertEqual(op('createBranch', branch='feature/test')[0], 400)
            self.assertEqual(op('createBranch', branch='--force')[0], 400)
            self.assertEqual(op('createBranch', branch='bad..name')[0], 400)
            self.assertEqual(op('createBranch', branch='valid', start='--help')[0], 400)
            self.assertEqual(op('createBranch', branch='valid', checkout='false')[0], 400)
            (repo / 'untracked').write_text('keep')
            self.assertEqual(op('switchBranch', branch='feature/test')[0], 400)
            self.assertEqual(op('createBranch', branch='dirty-checkout', checkout=True)[0], 400)
            self.assertEqual(op('createBranch', branch='dirty-no-checkout', checkout=False)[0], 200)
            (repo / 'untracked').unlink()
            self.assertEqual(op('switchBranch', branch='feature/test')[0], 200)
            self.assertEqual(op('renameBranch', branch='feature/test', newName='feature/renamed')[0], 200)
            self.assertEqual(self.run_git('branch', '--show-current', repo=repo).strip(), b'feature/renamed')
            self.assertEqual(op('deleteBranch', branch='feature/renamed')[0], 400)
            self.assertEqual(op('renameBranch', branch='feature/renamed', newName='main')[0], 400)
            self.assertEqual(op('switchBranch')[0], 200)
            self.assertEqual(op('deleteBranch', branch='feature/renamed')[0], 200)
            self.assertEqual(op('createBranch', branch='unmerged')[0], 200)
            (repo / 'unique').write_text('keep this commit')
            self.run_git('add', '.', repo=repo)
            self.run_git('commit', '-m', 'unmerged', repo=repo)
            self.assertEqual(op('switchBranch')[0], 200)
            self.assertEqual(op('deleteBranch', branch='unmerged')[0], 422)
            self.assertIn(b'unmerged', self.run_git('branch', repo=repo))
            worktree = Path(remote_dir) / 'worktree'
            self.run_git('worktree', 'add', str(worktree), 'dirty-no-checkout', repo=repo)
            self.assertEqual(op('deleteBranch', branch='dirty-no-checkout')[0], 422)
            self.run_git('worktree', 'remove', str(worktree), repo=repo)
            remote = Path(remote_dir) / 'remote.git'
            self.run_git('init', '--bare', str(remote), repo=repo)
            self.run_git('remote', 'add', 'github', str(remote), repo=repo)
            self.assertEqual(self.request(route)[1]['remotes'], ['github'])
            self.assertEqual(op('pushBranch', remote='--help', remoteName='main')[0], 400)
            self.assertEqual(op('pushBranch', remote='github', remoteName='--delete')[0], 400)
            self.assertEqual(op('pushBranch', remote='github', remoteName='published', setUpstream=True)[0], 200)
            self.assertEqual(self.run_git('rev-parse', '--abbrev-ref', '@{upstream}', repo=repo).strip(), b'github/published')
            self.run_git('branch', 'github/published', first, repo=repo)
            self.assertEqual(op('trackBranch', branch='tracked', remoteBranch='github/published', createLocal=True, checkout=False)[0], 200)
            self.assertEqual(self.run_git('rev-parse', 'tracked', repo=repo), self.run_git('rev-parse', 'main', repo=repo))
            self.assertEqual(self.run_git('branch', '--show-current', repo=repo).strip(), b'main')
            self.assertEqual(op('trackBranch', branch='tracked2', remoteBranch='github/published', createLocal=True, checkout=True)[0], 200)
            self.assertEqual(self.run_git('branch', '--show-current', repo=repo).strip(), b'tracked2')
            self.assertEqual(op('trackBranch', remoteBranch='github/published', createLocal=False)[0], 200)
            self.assertEqual(op('trackBranch', remoteBranch='github/missing', createLocal=False)[0], 400)
            # Explicit push cannot overwrite a remote that is ahead.
            self.assertEqual(op('createBranch', branch='old', start=first, checkout=False)[0], 200)
            self.assertEqual(op('pushBranch', branch='old', remote='github', remoteName='published')[0], 422)
            # Changing another ref invalidates the displayed branch snapshot too.
            stale = self.request(route)[1]['revision']
            self.run_git('branch', 'external-change', repo=repo)
            self.assertEqual(self.request(route + '/operations', method='POST', body=json.dumps(
                dict(action='deleteBranch', branch='old', revision=stale)))[0], 409)

    def test_git_operations_roundtrip_and_validation(self):
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            repo = Path(directory).resolve()
            self.run_git('init', '-b', 'main', repo=repo)
            self.run_git('config', 'user.name', 'Operations Test', repo=repo)
            self.run_git('config', 'user.email', 'operations@example.invalid', repo=repo)
            identity = next(item['id'] for item in self.request('/v1/repositories')[1]
                            if item['path'] == str(repo))
            route = '/v1/repositories/' + identity

            def op(action, **fields):
                payload = dict(action=action, revision=self.request(route)[1]['revision'], **fields)
                return self.request(route + '/operations', method='POST', body=json.dumps(payload))

            self.assertEqual(self.request(route + '/operations', token='wrong', method='POST', body='{}')[0], 401)
            self.assertEqual(op('reset')[0], 400)
            self.assertEqual(op('stage', path='../outside')[0], 400)
            self.assertEqual(op('push')[0], 400)
            for body in ('[]', '{', '{"action": "commit"}'):
                self.assertIn(self.request(route + '/operations', method='POST', body=body)[0], (400, 409))
            repositories = Repositories([repo])
            with repositories.operation_lock:
                with self.assertRaises(FileExistsError):
                    repositories.operate(identity, {'action': 'fetch'})
            (repo / '中文 *.txt').write_text('one\n')
            (repo / 'keep.txt').write_text('untracked\n')
            self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
            self.assertEqual(op('unstage', path='中文 *.txt')[0], 200)
            self.assertTrue((repo / '中文 *.txt').exists())
            self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
            self.assertEqual(op('commit', message=' ')[0], 400)
            stale = self.request(route)[1]['revision']
            (repo / '中文 *.txt').write_text('two\n')
            self.assertEqual(self.request(route + '/operations', method='POST', body=json.dumps(
                dict(action='commit', revision=stale, message='stale')))[0], 409)
            self.assertEqual(op('commit', message='first')[0], 200)
            self.assertEqual(self.run_git('show', 'HEAD:中文 *.txt', repo=repo), b'one\n')
            self.assertEqual(op('commit', message='empty')[0], 400)
            self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
            self.assertEqual(op('unstage', path='中文 *.txt')[0], 200)
            self.assertEqual((repo / '中文 *.txt').read_text(), 'two\n')
            self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
            self.assertEqual(op('commit', message='second')[0], 200)
            self.run_git('mv', '中文 *.txt', 'renamed.txt', repo=repo)
            self.assertEqual(op('unstage', path='renamed.txt')[0], 200)
            self.assertTrue((repo / 'renamed.txt').exists())
            self.assertEqual(self.run_git('diff', '--cached', '--name-only', repo=repo), b'')
            self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
            self.assertEqual(op('stage', path='renamed.txt')[0], 200)
            self.assertEqual(op('commit', message='rename')[0], 200)
            self.run_git('mv', 'renamed.txt', '中文 *.txt', repo=repo)
            self.assertEqual(op('commit', message='restore name')[0], 200)
            (repo / 'keep.txt').unlink()
            with tempfile.TemporaryDirectory() as remote_dir:
                remote = Path(remote_dir) / 'remote.git'
                self.run_git('init', '--bare', str(remote), repo=repo)
                self.run_git('remote', 'add', 'origin', str(remote), repo=repo)
                self.run_git('push', '-u', 'origin', 'main', repo=repo)
                (repo / '中文 *.txt').write_text('three\n')
                self.assertEqual(op('pull')[0], 400)
                self.assertEqual(op('stage', path='中文 *.txt')[0], 200)
                self.assertEqual(op('commit', message='third')[0], 200)
                self.assertEqual(op('push')[0], 200)
                self.assertEqual(self.run_git('rev-parse', 'HEAD', repo=repo),
                                 self.run_git('rev-parse', 'main', repo=remote))
                other = Path(remote_dir) / 'other'
                self.run_git('clone', '-b', 'main', str(remote), str(other), repo=repo)
                self.run_git('config', 'user.name', 'Other', repo=other)
                self.run_git('config', 'user.email', 'other@example.invalid', repo=other)
                (other / 'remote.txt').write_text('remote\n')
                self.run_git('add', '.', repo=other)
                self.run_git('commit', '-m', 'remote change', repo=other)
                self.run_git('push', repo=other)
                self.assertEqual(op('fetch')[0], 200)
                self.assertEqual(op('pull')[0], 200)
                self.assertEqual((repo / 'remote.txt').read_text(), 'remote\n')
                (repo / 'local.txt').write_text('local\n')
                self.assertEqual(op('stage', path='local.txt')[0], 200)
                self.assertEqual(op('commit', message='local fork')[0], 200)
                (other / 'remote.txt').write_text('remote fork\n')
                self.run_git('commit', '-am', 'remote fork', repo=other)
                self.run_git('push', repo=other)
                before = self.run_git('rev-parse', 'HEAD', repo=repo)
                self.assertEqual(op('pull')[0], 422)
                self.assertEqual(op('push')[0], 422)
                self.assertEqual(self.run_git('rev-parse', 'HEAD', repo=repo), before)

    def test_symlink_outside_roots_excluded(self):
        outside = self.base / 'outside'
        outside.mkdir(exist_ok=True)
        self.run_git('init', repo=outside)
        link = self.root / 'escape'
        link.symlink_to(outside, target_is_directory=True)
        try:
            self.assertNotIn(str(outside), [item['path'] for item in Repositories([self.root]).list()])
        finally:
            link.unlink()

    def test_empty_repo_and_worktree(self):
        empty = self.root / 'empty'
        empty.mkdir()
        self.run_git('init', repo=empty)
        worktree = self.root / 'worktree'
        self.run_git('worktree', 'add', '-b', 'worktree-test', str(worktree))
        dangling = self.root / 'vendored'
        dangling.mkdir()
        (dangling / '.git').write_text('gitdir: ../missing/modules/vendored\n')
        repos = Repositories([self.root])
        items = {item['name']: item for item in repos.list()}
        self.assertNotIn('vendored', items)
        self.assertEqual((items['empty']['lastCommitDate'], items['empty']['changes']), (None, 0))
        self.assertEqual(repos.detail(repos.path(items['empty']['id']))['commits'], [])
        self.assertEqual(items['worktree']['branch'], 'worktree-test')
        self.assertEqual(repos.detail(repos.path(items['worktree']['id']))['commits'][0]['subject'], 'initial')

    def test_normalize_remote(self):
        cases = {
            'git@github.com:example/BranchPocket.git': 'github.com/example',
            'https://github.com/example/BranchPocket.git': 'github.com/example',
            'https://user:pw@git.example.org/demo/app/ios.git': 'git.example.org/demo',
            'ssh://git@192.0.2.5:2222/studio/app.git': '192.0.2.5/studio',
            'http://192.0.2.5/demo/app.git': '192.0.2.5/demo',
            '/Users/me/backup.git': None,
            '../other': None,
        }
        for url, expected in cases.items():
            self.assertEqual(normalize_remote(url), expected, url)

    def test_nested_parent_and_source(self):
        parent = self.root / 'parent'
        parent.mkdir()
        self.run_git('init', repo=parent)
        self.run_git('remote', 'add', 'origin', 'git@github.com:someone/parent.git', repo=parent)
        child = parent / 'components' / 'child'
        child.mkdir(parents=True)
        self.run_git('init', repo=child)
        items = {item['name']: item for item in self.request('/v1/repositories')[1]}
        self.assertEqual(items['child']['parentId'], items['parent']['id'])
        self.assertIsNone(items['parent']['parentId'])
        self.assertEqual(items['parent']['source'], 'github.com/someone')
        self.assertEqual({item['root'] for item in items.values()}, {str(self.root.resolve())})
        self.assertIsNone(items[self.repo.name]['source'])

    def test_groups_roundtrip_conflict_and_validation(self):
        code, empty = self.request('/v1/groups')
        self.assertEqual((code, empty['revision'], empty['groups']), (200, 0, []))
        repo_id = next(i['id'] for i in self.request('/v1/repositories')[1] if i['name'] == self.repo.name)
        document = {'revision': 0, 'favorites': [repo_id], 'sourceNames': {'github.com/example': '个人'},
                    'groups': [{'id': 'g-1', 'name': ' 智能家居 ', 'repositories': [repo_id, repo_id]}]}
        code, saved = self.request('/v1/groups', method='PUT', body=json.dumps(document))
        self.assertEqual((code, saved['revision']), (200, 1))
        self.assertEqual(saved['groups'][0], {'id': 'g-1', 'name': '智能家居', 'repositories': [repo_id]})
        self.assertEqual(self.request('/v1/groups')[1], saved)
        self.assertEqual((self.config_dir / 'groups.json').stat().st_mode & 0o777, 0o600)
        # A second phone still holding revision 0 must not overwrite the first phone's change.
        code, conflict = self.request('/v1/groups', method='PUT', body=json.dumps(document))
        self.assertEqual((code, conflict['current']['revision']), (409, 1))
        bad = [b'not json', json.dumps({'revision': 1, 'favorites': ['../../etc']}),
               json.dumps({'revision': 1, 'groups': [{'id': 'x', 'name': 'a' * 41}]}),
               json.dumps({'revision': 1, 'groups': [{'id': '../x', 'name': 'a'}]})]
        for body in bad:
            self.assertEqual(self.request('/v1/groups', method='PUT', body=body)[0], 400, body)
        self.assertEqual(self.request('/v1/groups', method='PUT', body='x' * (65 * 1024))[0], 413)
        self.assertEqual(self.request('/v1/repositories', method='PUT', body='{}')[0], 405)
        self.assertEqual(self.request('/v1/groups', method='PUT', body='{}', token='wrong')[0], 401)
        self.assertEqual(self.request('/v1/groups')[1]['revision'], 1)

    def test_credentials_private(self):
        self.assertEqual((self.config_dir / 'key.pem').stat().st_mode & 0o777, 0o600)
        self.assertEqual((self.config_dir / 'devices.json').stat().st_mode & 0o777, 0o600)
        self.assertNotIn(self.token, (self.config_dir / 'devices.json').read_text())

if __name__ == '__main__':
    unittest.main()
