import http.client
import json
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from branchpocket import make_server, scrub


def call(name, arguments, identity='1'):
    return dict(role='assistant', content=None, tool_calls=[
        dict(id=identity, type='function', function=dict(name=name, arguments=json.dumps(arguments)))])


class AITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        base = Path(cls.temp.name).resolve()
        cls.root = base / 'projects'
        cls.root.mkdir()
        (base / 'config.json').write_text(json.dumps(dict(host='127.0.0.1', port=0, roots=[str(cls.root)])))
        cls.server = make_server(base / 'config.json', ('127.0.0.1', 0))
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

    def setUp(self):
        self.server.ai.key = 'test-key'
        self.server.ai.review = lambda messages, tools: True
        self.directory = tempfile.TemporaryDirectory(dir=self.root)
        self.repo = Path(self.directory.name).resolve()
        self.git('init', '-b', 'main')
        self.git('config', 'user.name', 'AI Test')
        self.git('config', 'user.email', 'ai@example.invalid')
        (self.repo / 'a.txt').write_text('first\n')
        self.git('add', '.')
        self.git('commit', '-m', 'feat: first')
        identity = next(i['id'] for i in self.request('/v1/repositories')[1] if i['path'] == str(self.repo))
        self.route = '/v1/repositories/' + identity

    def tearDown(self):
        self.directory.cleanup()

    def git(self, *args):
        return subprocess.run(['git', '-C', str(self.repo), *args], check=True, capture_output=True, text=True).stdout

    def request(self, route, body=None):
        client = http.client.HTTPSConnection('localhost', self.server.server_port,
                                             context=ssl._create_unverified_context(), timeout=10)
        client.request('GET' if body is None else 'POST', route, body=None if body is None else json.dumps(body),
                       headers={'Authorization': 'Bearer ' + self.token})
        response = client.getresponse()
        code, data = response.status, json.loads(response.read())
        client.close()
        return code, data

    def test_no_key_and_detail_flag(self):
        self.assertIs(self.request(self.route)[1]['ai'], True)
        self.server.ai.key = ''
        self.assertIs(self.request(self.route)[1]['ai'], False)
        with patch('branchpocket.deepseek', side_effect=AssertionError('must not call DeepSeek')):
            for name in ('commit-message', 'explain', 'overview', 'chat', 'execute'):
                code, data = self.request(self.route + '/ai/' + name, {})
                self.assertEqual(code, 503)
                self.assertIn('DeepSeek API Key', data['error'])

    def test_commit_message_skips_secret_files(self):
        self.assertEqual(self.request(self.route + '/ai/commit-message', {}), (400, {'error': '没有已暂存的改动'}))
        (self.repo / 'a.txt').write_text('second visible change\n')
        (self.repo / '.env').write_text('TOKEN=super-secret-value\n')
        self.git('add', '.')
        with patch('branchpocket.deepseek', return_value=dict(role='assistant', content=' feat: 改一下\n')) as model:
            code, data = self.request(self.route + '/ai/commit-message', {})
        self.assertEqual((code, data), (200, {'message': 'feat: 改一下'}))
        sent = json.dumps(model.call_args[0][1], ensure_ascii=False)
        self.assertIn('second visible change', sent)
        self.assertIn('feat: first', sent)
        self.assertNotIn('super-secret-value', sent)
        self.assertNotIn('test-key', sent)

    def test_scrub(self):
        diff = ('diff --git a/ok.txt b/ok.txt\n@@ -1 +1 @@\n+fine\n'
                'diff --git a/config/prod.pem b/config/prod.pem\n@@ -0,0 +1 @@\n+KEY\n'
                'diff --git a/Release.xcconfig b/Release.xcconfig\n@@ -0,0 +1 @@\n+X\n')
        text = scrub(diff)
        self.assertIn('+fine', text)
        self.assertNotIn('KEY', text)
        self.assertIn('已省略 2 个', text)
        self.assertIn('已截断', scrub('x' * 100, 10))

    def test_explain_and_model_failure(self):
        sha = self.git('rev-parse', 'HEAD').strip()
        with patch('branchpocket.deepseek', return_value=dict(content='新增 a.txt')) as model:
            self.assertEqual(self.request(self.route + '/ai/explain', {'commit': sha}), (200, {'text': '新增 a.txt'}))
            self.assertIn('first', model.call_args[0][1][1]['content'])
            self.assertEqual(self.request(self.route + '/ai/explain', {'commit': 'abcd1234'})[0], 404)
            self.assertEqual(self.request(self.route + '/ai/explain', {'path': 'a.txt'})[0], 400)
        from branchpocket import AIError
        with patch('branchpocket.deepseek', side_effect=AIError(502, 'DeepSeek 响应超时')):
            self.assertEqual(self.request(self.route + '/ai/explain', {'commit': sha}),
                             (502, {'error': 'DeepSeek 响应超时'}))

    def test_overview_excludes_untracked_caches_and_validates(self):
        self.assertEqual(self.request(self.route + '/ai/overview', {}), (400, {'error': '没有已跟踪文件的改动'}))
        (self.repo / 'a.txt').write_text('tracked edit\n')
        (self.repo / 'new.swift').write_text('let added = 1\n')
        (self.repo / 'prod.pem').write_text('PRIVATE-KEY-BYTES\n')
        reply = json.dumps(dict(headline='改了 a.txt', points=['x', 3], risks=[],
                                suggestions=[dict(title='提交', prompt='全部提交'), dict(title='坏的')]))
        with patch('branchpocket.deepseek', return_value=dict(content='```json\n' + reply + '\n```')) as model:
            code, data = self.request(self.route + '/ai/overview', {})
            self.assertEqual(code, 200)
            self.assertEqual(data, dict(headline='改了 a.txt', points=['x'], risks=[],
                                        suggestions=[dict(title='提交', prompt='全部提交')]))
            sent = model.call_args[0][1][1]['content']
            self.assertIn('tracked edit', sent)
            self.assertNotIn('let added = 1', sent)
            self.assertNotIn('new.swift', sent)
            self.assertNotIn('PRIVATE-KEY-BYTES', sent)
            self.git('add', 'a.txt')  # staging alone does not change what the model would see
            self.assertEqual(self.request(self.route + '/ai/overview', {}), (200, data))
            self.assertEqual(model.call_count, 1)
            self.request(self.route + '/ai/overview', {'refresh': True})
            self.assertEqual(model.call_count, 2)
        (self.repo / 'a.txt').write_text('another edit\n')
        with patch('branchpocket.deepseek', return_value=dict(content='不是 JSON')):
            self.assertEqual(self.request(self.route + '/ai/overview', {})[0], 502)

    def test_chat_reads_then_proposes_stripped_plan(self):
        (self.repo / 'b.txt').write_text('new\n')
        replies = [call('get_status', {}),
                   call('propose_plan', {'summary': 'x', 'steps': [{'action': 'reset'}]}, '2'),
                   call('propose_plan', {'summary': '暂存并提交 b.txt', 'steps': [
                       {'action': 'stage', 'path': 'b.txt', 'revision': 'r', 'force': True},
                       {'action': 'commit', 'message': 'feat: add b'}]}, '3')]
        with patch('branchpocket.deepseek', side_effect=replies) as model:
            code, data = self.request(self.route + '/ai/chat', {'messages': [{'role': 'user', 'content': '帮我提交'}]})
        self.assertEqual(code, 200, data)
        self.assertEqual(data['plan']['steps'], [{'action': 'stage', 'path': 'b.txt'},
                                                 {'action': 'commit', 'message': 'feat: add b'}])
        self.assertEqual(data['revision'], self.request(self.route)[1]['revision'])
        tool_results = [m['content'] for m in model.call_args[0][1] if m['role'] == 'tool']
        self.assertIn('b.txt', tool_results[0])
        self.assertEqual(json.loads(tool_results[0])['checkedOut'], ['main'])  # the AI must not plan to delete it
        self.assertTrue(tool_results[1].startswith('错误'))
        self.assertEqual(self.request(self.route + '/ai/chat', {'messages': [{'role': 'assistant', 'content': 'x'}]})[0], 400)

    def test_general_chat_lists_repositories_and_never_plans(self):
        replies = [call('list_repositories', {}),
                   call('propose_plan', {'summary': 'x', 'steps': [{'action': 'push'}]}, '2'),
                   dict(role='assistant', content='有 1 个仓库')]
        with patch('branchpocket.deepseek', side_effect=replies) as model:
            code, data = self.request('/v1/ai/chat', {'messages': [{'role': 'user', 'content': '有哪些仓库'}]})
        self.assertEqual(code, 200, data)
        self.assertEqual(data, {'reply': '有 1 个仓库', 'plan': None, 'revision': None})
        tool_results = [m['content'] for m in model.call_args[0][1] if m['role'] == 'tool']
        self.assertIn(self.repo.name, tool_results[0])
        self.assertNotIn(str(self.root), tool_results[0])  # locations only, not absolute Mac paths
        self.assertTrue(tool_results[1].startswith('错误'))
        self.server.ai.key = ''
        self.assertEqual(self.request('/v1/ai/chat', {'messages': [{'role': 'user', 'content': 'x'}]})[0], 503)

    def test_command_steps_rejected_before_mutation(self):
        revision = self.request(self.route)[1]['revision']
        steps = [{'action': 'stage', 'path': 'a.txt'}, {'action': 'run', 'command': 'true'}]
        self.assertEqual(self.request(self.route + '/ai/execute', dict(revision=revision, steps=steps))[0], 400)
        self.assertEqual(self.request(self.route + '/operations', steps[1])[0], 400)

    def test_model_review_is_scoped_to_one_request(self):
        from branchpocket import ModelReview
        events = []
        review = ModelReview(events.append, timeout=0.01)
        self.assertFalse(review([], None))
        review.emit = lambda event: review.respond(events[0]['requestID'], True)
        self.assertFalse(review([], None))
        review.emit = lambda event: review.respond(event['requestID'], True)
        self.assertTrue(review([], None))
        self.server.ai.review = lambda messages, tools: False
        with patch('branchpocket.deepseek') as model:
            status, _ = self.request('/v1/ai/chat', {'messages': [{'role':'user','content':'hello'}]})
            self.assertEqual(status, 403)
            model.assert_not_called()

    def test_execute_runs_steps_and_rejects_stale_revision(self):
        (self.repo / 'b.txt').write_text('new\n')
        revision = self.request(self.route)[1]['revision']
        steps = [{'action': 'stage', 'path': 'b.txt'}, {'action': 'commit', 'message': 'feat: add b'}]
        code, data = self.request(self.route + '/ai/execute', {'revision': revision, 'steps': steps})
        self.assertEqual(code, 200, data)
        self.assertEqual(data['completed'], 2)
        self.assertEqual(self.git('log', '-1', '--format=%s').strip(), 'feat: add b')
        self.assertEqual(self.request(self.route + '/ai/execute', {'revision': revision, 'steps': steps})[0], 409)
        # A later failing step is reported, not raised.
        revision = self.request(self.route)[1]['revision']
        code, data = self.request(self.route + '/ai/execute', {'revision': revision, 'steps': [
            {'action': 'createBranch', 'branch': 'topic', 'checkout': False}, {'action': 'push'}, {'action': 'fetch'}]})
        self.assertEqual(code, 200)
        self.assertEqual([r['ok'] for r in data['results']], [True, False])
        self.assertEqual(data['completed'], 1)
        self.assertEqual(self.request(self.route + '/ai/execute', {'revision': revision, 'steps': []})[0], 400)


if __name__ == '__main__':
    unittest.main()
