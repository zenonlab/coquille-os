"""Fake OpenAI-compatible AI server for VM route 27-ia (the VM has no model).

Answers POST /v1/chat/completions as a stream (`data: {...}` then `data: [DONE]`, like llama-server), in three
pieces spaced out: « Réponse locale : <question> » (test data read by the route). Keeps the last body received in /tmp/faux-ia-requete.json.
GET /v1/models = startup witness. Usage: python3 -I faux-ia.py <port>
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer


class Faux(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        corps = b'{"data":[{"id":"faux"}]}'
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(corps)))
        self.end_headers()
        self.wfile.write(corps)

    def do_POST(self):
        brut = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        with open("/tmp/faux-ia-requete.json", "wb") as f:
            f.write(brut)
        question = json.loads(brut)["messages"][-1]["content"]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for morceau in ["Local ", "answer: ", question]:
            d = {"choices": [{"delta": {"content": morceau}}]}
            self.wfile.write(("data: " + json.dumps(d, ensure_ascii=False) + "\n\n").encode())
            self.wfile.flush()
            time.sleep(0.3)
        self.wfile.write(b"data: [DONE]\n\n")


HTTPServer(("127.0.0.1", int(sys.argv[1])), Faux).serve_forever()
