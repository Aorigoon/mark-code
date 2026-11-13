---
name: mcp-server
description: Build your own MCP server (Python, stdlib only) and connect it to Mark so its tools become engine tools. Use when the user asks for a new MCP server, or when a job needs a tool only a live server can provide (a local API, a database, a custom service).
metadata:
  opencode/slash: "true"
---
# MCP server maker

Mark sirf **remote (HTTP) MCP servers** se connect hota hai — local
(stdio) servers phone par run nahi hote (node nahi hai). Is liye apna
server **HTTP server** hota hai: Python (stdlib only, koi package
nahi) se likho, proot me background me chalao, phir `add_mcp` se
`http://127.0.0.1:PORT/mcp` par connect karo. Us ke tools phir engine
tools ban jate hain (`mcp_<server>_<tool>`).

## Steps

1. **python3 check karo** — rootfs me pehle se nahi hai:
   `run_command`: `python3 --version || apt-get install -y python3`
2. **Server file likho** — neeche template ko `write_file` se
   workspace me likho (e.g. `mcp-servers/my-server.py`). Apne tools
   `TOOLS` dict me dalo: har tool ek function hai (`args dict ->
   string`) + description + JSON input schema. Example tools
   (`echo`, `add`) hata ya badal sakte ho.
3. **Port chuno** — default 8765. Pehle se use ho to doosra lo
   (e.g. 8766). Port `sys.argv[1]` se aata hai.
4. **Chalao (background)** — `run_command`:
   `nohup python3 mcp-servers/my-server.py 8765 > mcp-servers/my-server.log 2>&1 &`
   Phir `sleep 2` karke log parho — "MCP server on http://..." aana
   chahiye. Error ho to log se fix karo.
5. **Test karo** — `run_command` (curl nahi hai, python3 se):
   `python3 -c "import urllib.request,json; print(urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8765/mcp', data=json.dumps({'jsonrpc':'2.0','id':1,'method':'tools/list','params':{}}).encode(), headers={'Content-Type':'application/json'})).read().decode())"`
   Tools ki list aani chahiye.
6. **Connect karo** — `add_mcp` tool: type `remote`, url
   `http://127.0.0.1:8765/mcp`, naam server ka naam. Engine reload ke
   baad tools available hote hain.

## Limits (user ko batao)

- Server **sirf tab chalta hai jab proot/app chal raha ho** — app
  band ho ya phone restart ho to server mar jata hai. Dobara chalane
  ke liye step 4 dobara karo (ya user ko batao ke server dobara
  start karna hoga).
- Server sirf **is phone par** chalta hai (127.0.0.1) — bahar se
  koi access nahi kar sakta.
- Secrets (API keys) server file me **kabhi hardcode mat karo** —
  env vars se parho (user `request_secret` se save karwata hai).

## Template (poora file — is ko copy karke apne tools dalo)

```python
#!/usr/bin/env python3
"""Tiny MCP server (Streamable HTTP) — Python stdlib only, no packages."""
import json
import sys
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
SESSION = uuid.uuid4().hex


def tool_echo(args):
    return args.get("text", "")


def tool_add(args):
    return str(float(args.get("a", 0)) + float(args.get("b", 0)))


TOOLS = {
    "echo": (
        "Wapas wahi text deta hai.",
        {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]},
        tool_echo,
    ),
    "add": (
        "Do numbers jorta hai.",
        {"type": "object", "properties": {"a": {"type": "number"}, "b": {"type": "number"}}, "required": ["a", "b"]},
        tool_add,
    ),
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, obj, status=200):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Mcp-Session-Id", SESSION)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path.rstrip("/") != "/mcp":
            return self._send({"jsonrpc": "2.0", "error": {"code": -32601, "message": "Only /mcp here."}}, 404)
        length = int(self.headers.get("Content-Length") or 0)
        try:
            req = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            return self._send({"jsonrpc": "2.0", "error": {"code": -32700, "message": "Bad JSON."}}, 400)
        method = req.get("method", "")
        rid = req.get("id")
        if method.startswith("notifications/"):
            return self._send({}, 202)
        if method == "initialize":
            return self._send({"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2025-03-26", "capabilities": {"tools": {}}, "serverInfo": {"name": "mark-mcp", "version": "1.0.0"}}})
        if method == "tools/list":
            tools = [{"name": n, "description": d, "inputSchema": s} for n, (d, s, _) in TOOLS.items()]
            return self._send({"jsonrpc": "2.0", "id": rid, "result": {"tools": tools}})
        if method == "tools/call":
            params = req.get("params") or {}
            name = params.get("name", "")
            entry = TOOLS.get(name)
            if entry is None:
                return self._send({"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": f"Unknown tool: {name}"}], "isError": True}})
            try:
                out = entry[2](params.get("arguments") or {})
            except Exception as e:
                return self._send({"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": f"Tool error: {e}"}], "isError": True}})
            return self._send({"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": str(out)}]}})
        return self._send({"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"Unknown method: {method}"}})


if __name__ == "__main__":
    print(f"MCP server on http://127.0.0.1:{PORT}/mcp", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
```
