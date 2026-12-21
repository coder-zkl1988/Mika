"""Loopback-only, ephemeral Harness protocol fixture. No user accounts or provider keys."""
from base64 import urlsafe_b64encode
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlsplit
from uuid import uuid4
from pathlib import Path
import argparse
import json
import secrets
import threading
import time

EXAMPLES = json.loads((Path(__file__).resolve().parents[2] / "app/src/androidTest/assets/a2ui/examples.json").read_text())


def card(name):
    return "```a2ui\n" + json.dumps(EXAMPLES[name], ensure_ascii=False, separators=(",", ":")) + "\n```"


API = "/api/v1/dsh"
LOCK = threading.RLock()
BLOB = "Offline attachment from the desktop fixture.\n".encode()
DIGEST = sha256(BLOB).hexdigest()
REMOTE = "a" * 32
files = {(REMOTE, DIGEST): BLOB}
items = {REMOTE: dict(id=REMOTE, revision=1, updated=int(time.time()*1000), deleted=False,
                      title="来自电脑的会话", messages=[
                          {"role":"user", "text":"请整理这次的会议记录。"},
                          {"role":"assistant", "text":card("delivery"),
                           "files":[dict(name="联调记录.txt", size=len(BLOB), sha256=DIGEST)]}])}
flows, access, refresh = {}, set(), set()


def token():
    return secrets.token_urlsafe(32)


def model(num, name, responses=False):
    return {"id":f"soyoung:{num}", "display_name":name, "input_modalities":["text","image"],
            "capabilities":{"responses":responses, "streaming":True,"tools":True,"reasoning_content":False},
            "context_window":65536, "supported_reasoning_levels":["low","high"]}


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, value, mime="application/json", status=200):
        data = value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.handle_api()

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
            with LOCK:
                self.route(path, params, data, body)
        except (ValueError, KeyError, AssertionError, TypeError):
            self.reply({"error":"contract mismatch"}, status=400)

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
            else:
                assert body["grant_type"] == "refresh_token" and body["refresh_token"] in refresh
                refresh.remove(body["refresh_token"])
            a, r = token(), token()
            access.add(a)
            refresh.add(r)
            return self.reply(dict(access_token=a,refresh_token=r,token_type="Bearer",expires_in=1800,
                refresh_expires_in=86400,session_id="local-session",tenant={"id":"test-tenant","name":"新氧豌豆联调"},
                user={"id":"fixture","username":"fixture","display_name":"模拟器测试"}))
        if path == "/logout":
            refresh.discard(body.get("refresh_token"))
            return self.reply(b"", status=204)
        if path == "/mcp":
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
        if path == "/v1/chat/completions":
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
                             for i, tool in enumerate(body["tools"])]
                    return self.reply({"choices":[{"message":{"role":"assistant", "tool_calls":calls},
                                                    "finish_reason":"tool_calls"}]})
                assert [m["content"] for m in messages if m["role"] == "tool"] == ["local result", "not found"]
            if body["model"] == "effort-probe":
                assert "reasoning" not in body
                if body["messages"][-1]["content"] == "retry":
                    if "reasoning_effort" in body:
                        return self.reply({}, status=422)
                else:
                    assert body["reasoning_effort"] == "high"
            return self.stream(False)
        if self.headers.get("Authorization","").removeprefix("Bearer ") not in access:
            return self.reply({}, status=401)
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
    server = ThreadingHTTPServer(("127.0.0.1",args.port), Fixture)
    print(f"http://127.0.0.1:{server.server_port}",flush=True)
    server.serve_forever()
