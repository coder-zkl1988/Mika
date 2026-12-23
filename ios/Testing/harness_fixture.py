"""Loopback-only, ephemeral Harness protocol fixture. No user accounts or provider keys."""
from base64 import urlsafe_b64encode, b64encode
from hashlib import sha256, sha1
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlsplit
from uuid import uuid4
from pathlib import Path
import argparse
import http.client
import os
import json
import queue
import secrets
import signal
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools' / 'mobile_workspace'))
from workspace import WorkspaceStore

EXAMPLES = json.loads((ROOT / "app/src/androidTest/assets/a2ui/examples.json").read_text())


def card(name):
    return "```a2ui\n" + json.dumps(EXAMPLES[name], ensure_ascii=False, separators=(",", ":")) + "\n```"


API = "/api/v1/dsh"
LOCK = threading.RLock()
BLOB = "Offline attachment from the desktop fixture.\n".encode()
DIGEST = sha256(BLOB).hexdigest()
REMOTE = "a" * 32
seed_files = {(REMOTE, DIGEST): BLOB}
seed_items = {REMOTE: dict(id=REMOTE, revision=1, updated=int(time.time()*1000), deleted=False,
                      title="来自电脑的会话", messages=[
                          {"role":"user", "text":"请整理这次的会议记录。"},
                          {"role":"assistant", "text":card("delivery"),
                           "files":[dict(name="联调记录.txt", size=len(BLOB), sha256=DIGEST)]}])}
flows, access, refresh = {}, {}, {}
histories, streams = {}, {}
SAMPLE = (ROOT / 'docs/mobile-workspace-v1.json').read_bytes()
MARKDOWN = '''## 会议小结

> 确认以下安排

1. 时间
   - 明天上午

| 事项 | 状态 |
| --- | --- |
| 准备材料 | 已完成 |

```swift
print("Ready")
```'''


def token():
    return secrets.token_urlsafe(32)


def model(num, name, responses=False):
    return {"id":f"soyoung:{num}", "display_name":name, "input_modalities":["text","image"],
            "capabilities":{"responses":responses, "streaming":True,"tools":True,"reasoning_content":False},
            "context_window":65536, "supported_reasoning_levels":["low","high"]}


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        # The HTTP/1.0 fixture handles one request per socket. Don't pool it for a later POST.
        self.send_header('Connection', 'close')
        super().end_headers()

    def reply(self, value, mime="application/json", status=200):
        data = value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path in ('/mock-slack', '/mock-discord'):
            self.channel_socket()
            return
        if self.path == '/agent-search':
            return self.reply(b'<!doctype html><meta name="viewport" content="width=device-width">'
                              b'<form action="/agent-results"><input type="search" name="q" placeholder="Search flowers">'
                              b'<button>Search</button></form><button>Send message</button><a href="/pay">Buy now</a>',
                              'text/html; charset=utf-8')
        if self.path == '/agent-results?q=orchid':
            return self.reply(b'<!doctype html><h1>Orchid result 731</h1>', 'text/html; charset=utf-8')
        if self.path == '/browser-fixture':
            self.reply(b'<!doctype html><meta name="viewport" content="width=device-width"><title>Orchid Lab</title>'
                       b'<h1>Orchid Lab</h1><p id="answer">Orchids bloom in spring.</p>'
                       b'<input type="password" value="hidden-input"><a href="/browser-file" download>Download note</a>'
                       b'<p><input type="search" placeholder="Search flowers"></p>',
                       'text/html; charset=utf-8')
            return
        if self.path == '/browser-file':
            self.send_response(200)
            self.send_header('Content-Disposition', 'attachment; filename="orchid.txt"')
            self.send_header('Content-Type', 'text/plain')
            self.send_header('Content-Length', '6')
            self.end_headers()
            self.wfile.write(b'orchid')
            return
        self.handle_api()

    def channel_socket(self):
        # RFC 6455 handshake and small text frames for the loopback-only channel tests.
        self.connection.settimeout(8)
        self.close_connection = True
        key = self.headers['Sec-WebSocket-Key']
        if not key:
            return self.send_error(400)
        accept = b64encode(sha1((key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest())
        self.wfile.write(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + b'\r\n\r\n')

        def send(obj):
            data = json.dumps(obj).encode()
            length = len(data)
            size = bytes([length]) if length < 126 else bytes([126]) + length.to_bytes(2, 'big')
            self.wfile.write(bytes([129]) + size + data)
            self.wfile.flush()

        def read():
            opcode, flag = self.rfile.read(2)
            assert opcode == 129 and flag & 128
            n = flag & 127
            if n == 126:
                n = int.from_bytes(self.rfile.read(2), 'big')
            assert n < 4096 and n != 127
            mask = self.rfile.read(4)
            return json.loads(bytes(b ^ mask[i % 4] for i, b in enumerate(self.rfile.read(n))))

        if self.path == '/mock-discord':
            send({'op': 10, 'd': {'heartbeat_interval': 30000}})
            identify = read()
            assert identify['op'] == 2 and identify['d']['intents'] == 4096
            send({'op': 0, 't': 'READY', 's': 9, 'd': {}})
            send({'op': 1})
            assert read() == {'op': 1, 'd': 9}
            send({'op': 11})
            send({'op': 0, 't': 'MESSAGE_CREATE', 's': 10, 'd': {'id': '15', 'channel_id': '43', 'author': {'id': '42'}, 'content': 'clinic'}})
            send({'op': 7})
        else:
            send({'type': 'hello'})
            send({'type': 'events_api', 'envelope_id': 'sample', 'payload': {'team_id': 'team', 'event': {'type': 'message', 'ts': '15', 'user': '42', 'channel': '43', 'channel_type': 'im', 'text': 'clinic'}}})
            assert read() == {'envelope_id': 'sample'}
            send({'type': 'disconnect'})

    def do_POST(self):
        self.handle_api()

    def handle_api(self):
        url = urlsplit(self.path)
        path = url.path.removeprefix(API)
        params = parse_qs(url.query)
        size = int(self.headers.get("Content-Length", 0))
        if size > 200 * 1024 ** 2:
            return self.reply({}, status=413)
        data = self.rfile.read(size)
        try:
            body = json.loads(data) if data and not path.startswith("/chat-history/files/") else {}
            if path == '/sample-workspace':
                return self.reply(SAMPLE)
            if path.startswith('/mcp'):
                return self.mcp(path, params, body)
            with LOCK:
                self.route(path, params, data, body)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The client cancelled a request.
        except (ValueError, KeyError, AssertionError, TypeError):
            self.reply({"error":"contract mismatch"}, status=400)

    def mcp(self, path, params, body):
        assert self.headers.get('Authorization') == 'Bearer fixture-token'
        assert self.headers.get('X-Workspace') == 'demo'
        if path in ('/mcp/events', '/mcp/foreign'):
            assert self.command == 'GET'
            sid = token()
            channel = queue.Queue()
            with LOCK:
                streams[sid] = channel
            try:
                self.send_response(200)
                self.send_header('Content-Type', 'text/event-stream')
                self.end_headers()
                endpoint = f'/mcp/message?session={sid}' if path == '/mcp/events' else 'http://127.0.0.1:1/other'
                self.wfile.write(f'event: endpoint\ndata: {endpoint}\n\n'.encode())
                self.wfile.flush()
                while path == '/mcp/events':
                    event = channel.get(timeout=10)
                    self.wfile.write(event)
                    self.wfile.flush()
                    if b'"id": 2,' in event:
                        break
            except queue.Empty:
                pass
            finally:
                with LOCK:
                    streams.pop(sid, None)
            return
        assert self.command == 'POST' and body['jsonrpc'] == '2.0'
        method = body['method']
        legacy = path == '/mcp/message'
        if legacy:
            with LOCK:
                channel = streams[params['session'][0]]
        else:
            assert path == '/mcp' and (method == 'initialize' or self.headers.get('Mcp-Session-Id') == 'fixture-session')
        if method == 'notifications/initialized':
            assert 'id' not in body
            return self.reply(b'', status=202)
        if method == 'initialize':
            result = dict(serverInfo=dict(name='Loopback', version='1'), capabilities={'tools': {}}, protocolVersion='2025-03-26')
        elif method == 'tools/list':
            result = dict(tools=[dict(name='echo', inputSchema={'type': 'object'})])
        else:
            assert method == 'tools/call' and body['params']['name'] == 'echo'
            result = dict(content=[dict(type='text', text=body['params']['arguments']['text'])])
        msg = json.dumps(dict(jsonrpc='2.0', id=body['id'], result=result)).encode()
        if not legacy and method == 'initialize':
            self.send_response(200)
            self.send_header('Mcp-Session-Id', 'fixture-session')
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            return self.wfile.write(msg)
        events = b'data: {"jsonrpc":"2.0","id":99,"result":{}}\n\ndata: ' + msg + b'\n\n'
        if legacy:
            channel.put(events)
            return self.reply(b'Accepted', mime='text/plain', status=202)
        return self.reply(events, mime='text/event-stream')

    def generate(self, messages, responses=False):
        content = messages[-1]['content']
        if messages[0]['content'].startswith('Choose one page control'):
            controls = json.loads(content)['controls']
            assert 'hidden-input' not in content
            answer = json.dumps({'index': next(c['index'] for c in controls if c['kind'] == 'fill'), 'value': 'orchid'})
        elif len(messages) == 1:
            assert content == 'Reply with the single word OK.'
            answer = 'OK'
        else:
            assert len(messages) == 2 and 'Extract lasting facts' in messages[0]['content']
            payload = json.loads(content)
            assert set(payload) == {'utterance', 'related'} and len(payload['related']) <= 10
            text = payload['utterance']
            ops = []
            if text in ('I prefer tea', '我喜欢喝茶', 'I prefer green tea'):
                op = 'update' if payload['related'] else 'add'
                ops.append(dict(op=op, kind='preference', content=text, quote=text, target='#1'))
            elif text == 'Forget my tea preference':
                ops.append(dict(op='forget', target='#1', quote=text))
            answer = json.dumps(dict(ops=ops))
        if responses:
            return self.reply(dict(status='completed', output_text=answer))
        return self.reply(dict(choices=[dict(message=dict(role='assistant', content=answer), finish_reason='stop')]))

    def route(self, path, params, data, body):
        if path == "/config":
            return self.reply(dict(enabled=True, client_id="dsh-desktop", contract_version="0.5.0"))
        if path == "/authorizations":
            redirect = urlsplit(body["redirect_uri"])
            assert redirect.hostname == "127.0.0.1" and redirect.scheme == "http" and redirect.port
            assert redirect.path == "/dsh/callback" and not redirect.query and not redirect.username
            assert body["code_challenge_method"] == "S256" and body["client_id"] == "dsh-desktop"
            auth = str(uuid4())
            flows[auth] = (body, token())
            return self.reply(dict(auth_id=auth, expires_in=120,
                authorize_url=f"http://127.0.0.1:{self.server.server_port}/desktop-login?auth_id={auth}"))
        if path == "/desktop-login":
            auth = params["auth_id"][0]
            request, ticket = flows[auth]
            if os.getenv("WAN_MANUAL_AUTH_UI") == "link" and "Safari" in self.headers.get("User-Agent", ""):
                reply = urlencode({"auth_id": auth, "identity_ticket": ticket, "state": request["state"]})
                link = "soyoung://login#" + reply.replace("&", "&amp;")
                return self.reply(f'<meta name="viewport" content="width=device-width"><a href="{link}">Return to Client</a>'.encode(),
                                  'text/html; charset=utf-8')
            if os.getenv("WAN_MANUAL_AUTH_UI") == "1" and "Safari" in self.headers.get("User-Agent", ""):
                flows[auth] = (request, "a" * 43)
                return self.reply(b'<!doctype html><meta name="viewport" content="width=device-width"><a href="soyoung://login?server=local">Return to Client</a>',
                                  'text/html; charset=utf-8')
            target = request["redirect_uri"] + "?" + urlencode(
                {"auth_id":auth,"identity_ticket":ticket,"state":request["state"]})
            self.send_response(302)
            self.send_header("Location",target)
            self.send_header("Cache-Control","no-store")
            self.end_headers()
            return
        if path == "/token":
            if body["grant_type"] == "identity_ticket":
                flow, ticket = flows.pop(body["auth_id"])
                assert body["identity_ticket"] == ticket
                challenge = urlsafe_b64encode(sha256(body["code_verifier"].encode()).digest()).decode().rstrip("=")
                assert flow["code_challenge"] == challenge
                # Reserved callback ports let tests simulate separate identities on one fixture.
                port = urlsplit(flow['redirect_uri']).port
                user = f'fixture-{port}' if 49680 <= port <= 49689 else 'fixture'
            else:
                assert body["grant_type"] == "refresh_token" and body["refresh_token"] in refresh
                user = refresh.pop(body["refresh_token"])
            a, r = token(), token()
            access[a] = refresh[r] = user
            return self.reply(dict(access_token=a,refresh_token=r,token_type="Bearer",expires_in=1800,
                refresh_expires_in=86400,session_id="local-session",tenant={"id":"test-tenant","name":"新氧豌豆联调"},
                user={"id":user,"username":user,"display_name":"模拟器测试"}))
        if path == "/logout":
            refresh.pop(body.get("refresh_token"), None)
            return self.reply(b"", status=204)
        if path == "/tool-probe-mcp":
            method = body["method"]
            if method == "notifications/initialized":
                return self.reply(b"", status=202)
            if method == "initialize":
                result = {"protocolVersion":"2025-03-26", "capabilities":{"tools":{}},
                          "serverInfo":{"name":"Fixture", "version":"1"}}
            elif method == "tools/list":
                result = {"tools":[{"name":name, "inputSchema":{"type":"object"}}
                                   for name in ("lookup", "missing")]}
            else:
                assert method == "tools/call" and body["params"]["arguments"] == {"key":"local-probe"}
                failed = body["params"]["name"] == "missing"
                result = {"isError":failed, "content":[{"type":"text", "text":"not found" if failed else "local result"}]}
            return self.reply({"jsonrpc":"2.0", "id":body["id"], "result":result})
        if path in ("/v1/chat/completions", "/v1/responses", "/chat/completions", "/responses"):
            responses = path.endswith("/responses")
            turns = body["input" if responses else "messages"]
            question = next((item.get("content") for item in reversed(turns) if item.get("role") == "user"), None)
            if question == "phone-external-probe":
                assert all(t.get("function", t).get("name") != "iphone_action" for t in body.get("tools", []))
                return self.stream(responses, "external-tools-isolated")
            if isinstance(question, str) and question.startswith("phone-probe-"):
                outputs = [item for item in turns if item.get("role") == "tool" or item.get("type") == "function_call_output"]
                n = len(outputs)
                if n:
                    assert outputs[-1].get("call_id" if responses else "tool_call_id") == f"pc-{n-1}"
                    result = outputs[-1]["output" if responses else "content"]
                    if question in ("phone-probe-review", "phone-probe-calendar", "phone-probe-share"):
                        assert not body.get("tools")
                        if question == "phone-probe-share" and "unavailable or unconfirmed" in result:
                            return self.stream(responses, "系统未确认分享结果。")
                        assert "Stopped by user" in result
                        return self.stream(responses, "已拒绝本机操作。")
                    assert "Read-only" in result
                limit = 10 if question == "phone-probe-budget" else 7
                if n == limit:
                    assert bool(body.get("tools")) == (limit < 10)
                    return self.stream(responses, f"phone-ok-{n}")
                assert len(body["tools"]) == 1
                definition = body["tools"][0]
                assert (definition if responses else definition["function"])["name"] == "iphone_action"
                args = {"action":"capabilities"}
                if question in ("phone-probe-review", "phone-probe-share"):
                    args = {"action":"share", "text":"Local review sample"}
                if question == "phone-probe-calendar":
                    args = {"action":"calendar", "text":"QA local meeting", "start":"2030-01-01T10:00:00Z", "end":"2030-01-01T11:00:00Z"}
                call = {"name":"iphone_action", "arguments":json.dumps(args)}
                if responses:
                    return self.reply({"status":"completed", "output":[dict(call, type="function_call", call_id=f"pc-{n}")]})
                return self.reply({"choices":[{"message":{"role":"assistant","tool_calls":[{"id":f"pc-{n}","type":"function","function":call}]},"finish_reason":"tool_calls"}]})
        if path == "/v1/chat/completions":
            messages = body["messages"]
            prompt = next((m["content"] for m in reversed(messages) if m["role"] == "user"), "")
            if isinstance(prompt, str) and prompt.startswith("browser-probe orchid "):
                assert any(t["function"]["name"] == "web_browser" for t in body["tools"])
                if messages[-1]["role"] == "user":
                    args = {"action": "open", "value": prompt.split()[-1]}
                else:
                    page = json.loads(messages[-1]["content"])
                    if 'Orchid result 731' in page['text']:
                        return self.stream(False, '已查到兰花编号 731。')
                    controls = page["controls"]
                    assert all(c['label'] in ('Search flowers', 'Search') for c in controls)
                    action = 'fill' if any(c['kind'] == 'fill' for c in controls) else 'click'
                    args = {'action': action, 'snapshot': page['snapshot'],
                            'index': next(c['index'] for c in controls if c['kind'] == action)}
                    if action == 'fill':
                        args['value'] = 'orchid'
                call = {"id": str(uuid4()), "type": "function",
                        "function": {"name": "web_browser", "arguments": json.dumps(args)}}
                return self.reply({"choices": [{"message": {"role": "assistant", "tool_calls": [call]},
                                                "finish_reason": "tool_calls"}]})
            # An unconfigured tool may fail while the assistant still produces a useful answer.
            if body["model"] == "test-model" and body["messages"][-1]["content"] == "steps-probe":
                calls = [{"id": f"step-{i}", "type": "function",
                          "function": {"name": f"unconfigured_{i}", "arguments": "{}"}} for i in range(2)]
                return self.reply({"choices": [{"message": {"role": "assistant", "tool_calls": calls},
                                                "finish_reason": "tool_calls"}]})
            if body["model"] == "stop-probe":
                # Hold the stream open after its first chunk so cancellation is observable.
                try:
                    return self.stream(False, pause_after_first=1)
                except (BrokenPipeError, ConnectionResetError):
                    return
            if body["model"] == "tool-probe":
                messages = body["messages"]
                if messages[-1]["role"] == "user":
                    content = messages[-1]["content"]
                    assert ">    批注：how much?" in content and "local excerpt" in content
                    assert content.count("[附件：") == 1
                    calls = [{"id":f"probe-{i}", "type":"function",
                              "function":{"name":tool["function"]["name"], "arguments":'{"key":"local-probe"}'}}
                             for i, tool in enumerate(body["tools"]) if tool["function"]["name"].startswith("mcp__")]
                    return self.reply({"choices":[{"message":{"role":"assistant", "tool_calls":calls},
                                                    "finish_reason":"tool_calls"}]})
                assert [m["content"] for m in messages if m["role"] == "tool"] == ["local result", "not found"]
            if not body.get('stream'):
                return self.generate(body['messages'])
            if body["model"] == "effort-probe":
                assert "reasoning" not in body
                if body["messages"][-1]["content"] == "retry":
                    if "reasoning_effort" in body:
                        return self.reply({}, status=422)
                else:
                    assert body["reasoning_effort"] == "high"
            return self.stream(False)
        user = access.get(self.headers.get('Authorization', '').removeprefix('Bearer '))
        if not user:
            return self.reply({}, status=401)
        if path == '/mobile/task-window' and os.getenv('WAN_TEST_CLOUD_UI') == '1':
            bridge = http.client.HTTPConnection('127.0.0.1', 49841, timeout=10)
            try:
                bridge.request('POST', API + '/mobile/task-window', body=json.dumps(body), headers={
                    'Authorization':'Bearer window-fixture','Content-Type':'application/json'})
                response = bridge.getresponse()
                return self.reply(json.loads(response.read()), status=response.status)
            finally:
                bridge.close()
        if path.startswith('/messaging/feishu/'):
            if self.command == 'POST' and not self.headers.get('Idempotency-Key'):
                return self.reply({}, status=400)
            if path.endswith('/dialogue'):
                if body.get('text') == '/task':
                    dialogue_card = dict(kind='menu', title='云端任务', body='在这里创建任务、确认计划，或处理未完成的事项。', actions=[
                        dict(label='创建任务', token='create', style='input', symbol='create'),
                        dict(label='新建计划', token='schedule', style='input', symbol='calendar'),
                        dict(label='我的任务', token='list', style='normal', symbol='task'),
                        dict(label='我的计划', token='plans', style='normal', symbol='calendar'),
                        dict(label='需要处理', token='issues', style='normal', symbol='warning')])
                elif body.get('token') == 'schedule' and body.get('text') == '9':
                    dialogue_card = dict(kind='choice',title='你指哪个时间？',body='整理日报',
                            panel=dict(heading='整理日报',rows=[dict(text='北京时间',symbol='clock',tone='neutral')]),
                            actions=[dict(label='09:00',token='early',style='normal',symbol='clock'),
                                     dict(label='21:00',token='late',style='normal',symbol='clock')])
                elif body.get('text') == '/task review':
                    dialogue_card = dict(kind='review', title='确认任务', body='旧版摘要',
                        panel=dict(heading='汇总本周交付的文件数量', rows=[
                            dict(symbol='cloud', text='云端 · 无需手机在线', tone='info'),
                            dict(symbol='destination', text='本人飞书私聊', tone='neutral')]),
                        actions=[dict(label='确认执行', token='run-test', style='primary'),
                                 dict(label='选择设备', token='devices-test', style='normal',symbol='device'),
                                 dict(label='改为计划', token='plan-test', style='input',symbol='calendar')])
                elif body.get('token') in ('run-test', 'retry-test'):
                    failed = body['token'] == 'run-test'
                    dialogue_card = dict(kind='task', title='汇总本周交付的文件数量', body='旧版摘要', id='round-trip',
                        panel=dict(heading='汇总本周交付的文件数量', rows=[
                            dict(symbol='execution', text='执行成功', tone='success'),
                            dict(symbol='destination', text='投递失败' if failed else '已发送至本人飞书私聊',tone='warning' if failed else 'success')],
                            result='本周共交付 8 份文件。' if failed else '本周共交付 8 份文件。\n产品文档 2 份\n设计稿 3 份\n测试记录 2 份\n会议纪要 1 份'), files=[dict(file_id='report', name='result.txt')],
                        actions=[dict(label='仅补发结果', token='retry-test', style='primary')] if failed else [])
                elif body.get('token') == 'fixture-confirm':
                    dialogue_card = dict(kind='plan', title='计划已启用', body='每天 09:00 · 整理日报', actions=[])
                elif (body.get('text') == '/task daily' or body.get('token') == 'early') and body.get('zone'):
                    dialogue_card = dict(kind='plan', title='定时计划', body='整理日报\n每天 09:00 · 云端\n结果发至本人飞书私聊。',
                                schedule={'task':'整理日报', 'time':'09:00', 'repeat':'每天', 'next':'2026-12-22 09:00','caption':'下次执行 12月22日 · 北京时间',
                                          'zone':'Asia/Shanghai', 'place':'云端执行', 'device':False, 'recipient':'本人飞书私聊',
                                          'notice':'确认后生效，预览有效期 10 分钟'},
                                actions=[dict(label='确认启用', token='fixture-confirm', style='primary'),
                                         dict(label='取消计划', token='fixture-cancel', style='danger'),
                                         dict(label='我的计划', token='fixture-list', style='normal')])
                else:
                    return self.reply({}, status=400)
                return self.reply(dict(status_code=200, data=dialogue_card))
            if path.endswith('/me'):
                return self.reply(dict(status_code=200, data=dict(bound=True, version=1, state='active')))
            if path.endswith('/plans'):
                plan = dict(plan_id='plan-test', state='active', version=1, frequency='weekly',
                            zone='Asia/Shanghai', text='每周汇总项目进度', next_due_at='2027-01-04T01:00:00Z',
                            target=dict(kind='cloud'))
                return self.reply(dict(status_code=200, data=dict(items=[plan], next_cursor=None)))
            if path.endswith('/devices'):
                return self.reply(dict(status_code=200, data=dict(items=[])))
            if path.endswith('/tasks'):
                task = dict(task_id='round-trip', execution='succeeded', version=3, result='8', text='汇总本周交付的文件数量',
                            delivery=dict(id='receipt', status='failed', can_retry=True),
                            files=[dict(file_id='report', name='result.txt')])
                return self.reply(dict(status_code=200, data=dict(items=[task], next_cursor=None)))
            if path.endswith('/tasks/round-trip/files/report'):
                return self.reply(b'fixture report', 'text/plain')
            if path.endswith('/plans/preview') and body.get('text') == 'weekly':
                return self.reply(dict(status_code=200, data=dict(plan_id='p', preview_id='v1', version=1,
                    state='draft', zone=body['zone'], frequency=body['frequency'], target=dict(kind='cloud'))))
            return self.reply({},status=404)
        if path == '/mobile-workspace':
            if user == 'fixture-49689':
                return self.reply({}, status=404)
            store = self.server.workspace
            if self.command == 'GET':
                return self.reply(store.read('test-tenant', user))
            return self.reply(store.save('test-tenant', user, body))
        items, files = histories.setdefault(user, (seed_items.copy(), seed_files.copy()))
        if path == "/models":
            return self.reply({"object":"list","data":[model(1,"测试对话"),model(2,"测试推理",True)]})
        if path in ("/chat/completions", "/responses"):
            responses = path == "/responses"
            assert body["model"] == ("soyoung:2" if responses else "soyoung:1")
            assert body["input" if responses else "messages"][-1]["role"] == "user"
            messages = body["input" if responses else "messages"]
            if messages[-1]["content"] == "wide-table":
                return self.stream(responses, "| 指标 | 去年 | 今年 |\n| --- | ---: | ---: |\n| 利润 | 3% | 5% |")
            if messages[-1]["content"] == "table-preview":
                return self.stream(responses, """### 公司自身

| 看点 | 为什么重要 |
| --- | --- |
| 季度财报 | 对比营收和净利润的变化，判断公司盈利是否稳定、是否具有持续性。 |
| 收入结构：平台信息服务（广告和预约）与自营业务的占比 | 两类业务的成本不同。 |
| 用户与流量 | 反映核心流量入口是否被侵蚀。 |
| 现金储备 | 结合经营现金流判断资金是否充足。 |

**下一步**：核对[原始财报](https://example.org/report)。""")
            if not body.get('stream'):
                return self.generate(messages, responses)
            if messages[-1]['content'] == 'markdown':
                return self.stream(responses, MARKDOWN)
            if messages[-1]["content"] == "cards":
                assert "urn:iyoung:cards:1" in messages[0]["content"]
                return self.stream(responses, card("choice"))
            if messages[-1]["content"] == "哪天方便开会？\n✓ 周二下午 2:00":
                return self.stream(responses, card("confirm"))
            if messages[-1]["content"] == "按这个时间起草邀请吗？\n✓ 确认":
                return self.stream(responses, card("report"))
            return self.stream(responses)
        if path == "/chat-history" and self.command == "GET":
            after = int(params["after"][0])
            rows = sorted([v for v in items.values() if v["revision"] > after], key=lambda r:r["revision"])
            page = rows[:2]
            return self.reply({"items":page, "next":page[-1]["revision"] if page else after, "more":len(rows)>2})
        if path.startswith("/chat-history/files/"):
            thread, digest = path.split("/")[-2:]
            if self.command == "GET":
                if (thread,digest) not in files: return self.reply({}, status=404)
                return self.reply(files[(thread,digest)],"application/octet-stream")
            assert sha256(data).hexdigest() == digest
            assert self.headers.get_content_type() == "application/octet-stream"
            files[(thread,digest)] = data
            return self.reply({"size":len(data),"sha256":digest})
        if path == "/chat-history":
            assert set(body) == {"id","base","messages","title","deleted"}
            thread = body["id"]
            prev = items.get(thread)
            if prev and prev["revision"] != body["base"]:
                return self.reply({"status":"conflict","item":prev})
            need = [f["sha256"] for m in body["messages"] for f in m.get("files",[])
                    if (thread, f["sha256"]) not in files]
            if need: return self.reply({"status":"missing","missing":need})
            body.pop("base")
            if body["deleted"]:
                for k in list(files):
                    if k[0] == thread: del files[k]
            items[thread] = dict(body, revision=max(v["revision"] for v in items.values())+1,updated=int(time.time()*1000))
            return self.reply({"status":"saved", "item":items[thread]})
        self.reply({},status=404)

    def stream(self, responses, payload=None, pause_after_first=0.1):
        self.send_response(200)
        self.send_header("Content-Type","text/event-stream")
        self.end_headers()
        chunks = ["已收到", "你的消息，", "流式联调成功。"]
        if payload:
            chunks = [payload[:40], payload[40:100], payload[100:]]
        if responses:
            events = [{"type":"response.output_text.delta","delta":c} for c in chunks]
            events.append({"type":"response.completed","response":{"usage":{"input_tokens":12,"output_tokens":9}}})
        else:
            events = [{"choices":[{"delta":{"content":c}}]} for c in chunks]
            events.append({"choices":[{"finish_reason":"stop","delta":{}}],"usage":{"prompt_tokens":12,"completion_tokens":9}})
        for index, row in enumerate(events):
            self.wfile.write(("data: "+json.dumps(row,ensure_ascii=False)+"\n\n").encode())
            self.wfile.flush()
            time.sleep(pause_after_first if index == 0 else 0.1)
        if not responses: self.wfile.write(b"data: [DONE]\n\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port",type=int,default=0)
    args = parser.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(('127.0.0.1', args.port), Fixture) as server:
        server.workspace = WorkspaceStore(Path(tmp) / 'workspace.sqlite')
        print(f'http://127.0.0.1:{server.server_port}', flush=True)
        server.serve_forever()
