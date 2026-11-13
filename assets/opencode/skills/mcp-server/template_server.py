#!/usr/bin/env python3
"""Tiny MCP server (Streamable HTTP) — Python stdlib only, no packages.

Run:  python3 template_server.py [PORT]   (default 8765)
Add:  add_mcp, type remote, url http://127.0.0.1:8765/mcp
Tools add karne ke liye TOOLS dict me entry dalo (neeche dekho).
"""
import json
import sys
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
SESSION = uuid.uuid4().hex


# --- Tools: har tool ek function hai (args dict -> string) ---
def tool_echo(args):
    return args.get("text", "")


def tool_add(args):
    return str(float(args.get("a", 0)) + float(args.get("b", 0)))


TOOLS = {
    # name: (description, input_schema, function)
    "echo": (
        "Wapas wahi text deta hai.",
        {
            "type": "object",
            "properties": {"text": {"type": "string"}},
            "required": ["text"],
        },
        tool_echo,
    ),
    "add": (
        "Do numbers jorta hai.",
        {
            "type": "object",
            "properties": {"a": {"type": "number"}, "b": {"type": "number"}},
            "required": ["a", "b"],
        },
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
            return self._send(
                {
                    "jsonrpc": "2.0",
                    "error": {"code": -32601, "message": "Only /mcp here."},
                },
                404,
            )
        length = int(self.headers.get("Content-Length") or 0)
        try:
            req = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            return self._send(
                {
                    "jsonrpc": "2.0",
                    "error": {"code": -32700, "message": "Bad JSON."},
                },
                400,
            )
        method = req.get("method", "")
        rid = req.get("id")
        if method.startswith("notifications/"):
            return self._send({}, 202)
        if method == "initialize":
            return self._send(
                {
                    "jsonrpc": "2.0",
                    "id": rid,
                    "result": {
                        "protocolVersion": "2025-03-26",
                        "capabilities": {"tools": {}},
                        "serverInfo": {"name": "mark-mcp", "version": "1.0.0"},
                    },
                }
            )
        if method == "tools/list":
            tools = [
                {"name": n, "description": d, "inputSchema": s}
                for n, (d, s, _) in TOOLS.items()
            ]
            return self._send(
                {"jsonrpc": "2.0", "id": rid, "result": {"tools": tools}}
            )
        if method == "tools/call":
            params = req.get("params") or {}
            name = params.get("name", "")
            entry = TOOLS.get(name)
            if entry is None:
                return self._send(
                    {
                        "jsonrpc": "2.0",
                        "id": rid,
                        "result": {
                            "content": [
                                {
                                    "type": "text",
                                    "text": f"Unknown tool: {name}",
                                }
                            ],
                            "isError": True,
                        },
                    }
                )
            try:
                out = entry[2](params.get("arguments") or {})
            except Exception as e:
                return self._send(
                    {
                        "jsonrpc": "2.0",
                        "id": rid,
                        "result": {
                            "content": [
                                {"type": "text", "text": f"Tool error: {e}"}
                            ],
                            "isError": True,
                        },
                    }
                )
            return self._send(
                {
                    "jsonrpc": "2.0",
                    "id": rid,
                    "result": {
                        "content": [{"type": "text", "text": str(out)}]
                    },
                }
            )
        return self._send(
            {
                "jsonrpc": "2.0",
                "id": rid,
                "error": {"code": -32601, "message": f"Unknown method: {method}"},
            }
        )


if __name__ == "__main__":
    print(f"MCP server on http://127.0.0.1:{PORT}/mcp", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
