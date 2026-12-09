"""Drive the native hello executable against a scripted HTTP Runtime API."""
import json
import os
import subprocess
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

BINARY = Path(__file__).resolve().parents[1] / ".lake/build/bin/hello"
ROOT = "/2018-06-01/runtime/invocation/"


def run(events, *, post_status=202, disconnect=False, content_length=False, ack_body=b""):
    calls = []
    events = iter(events)

    class Api(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            calls.append(("GET", self.path))
            event = next(events, None)
            if event is None:
                self.send_error(503)
                return
            request_id, payload = event
            self.send_response(200)
            if request_id is not None:
                self.send_header("Lambda-Runtime-Aws-Request-Id", request_id)
            self.send_header("Lambda-Runtime-Deadline-Ms", "800")
            self.send_header("Lambda-Runtime-Invoked-Function-Arn", "arn:test")
            if content_length:
                self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            try:
                self.wfile.write(payload)
            except (BrokenPipeError, ConnectionResetError):
                pass  # The client stops reading after the size limit.

        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            calls.append(("POST", self.path, json.loads(body)))
            if disconnect:
                self.connection.close()
                return
            self.send_response(post_status)
            self.send_header("Content-Length", str(len(ack_body)))
            self.end_headers()
            try:
                self.wfile.write(ack_body)
            except (BrokenPipeError, ConnectionResetError):
                pass

    with HTTPServer(("127.0.0.1", 0), Api) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            env = dict(os.environ, AWS_LAMBDA_RUNTIME_API=f"127.0.0.1:{server.server_port}")
            proc = subprocess.run([BINARY], env=env, capture_output=True, timeout=30)
        finally:
            server.shutdown()
            thread.join()
    assert proc.returncode != 0, "fatal protocol failures must terminate"
    return calls


class RuntimeTests(unittest.TestCase):
    def test_warm_reuse(self):
        calls = run([("first", b'{"name":"Lean"}'), ("bad", b"{"), ("last", b'{"name":"again"}')])
        poll = ("GET", ROOT + "next")
        self.assertEqual(calls, [
            poll, ("POST", ROOT + "first/response", {"message": "Hello, Lean!"}),
            poll, ("POST", ROOT + "bad/error", {"errorType": "InvalidEvent", "errorMessage": "InvalidEvent"}),
            poll, ("POST", ROOT + "last/response", {"message": "Hello, again!"}), poll])

    def test_event_byte_limit(self):
        exact = b'{"name":"Lean"}'.ljust(6 * 1024 * 1024)
        for known_length in (True, False):
            with self.subTest(content_length=known_length):
                calls = run([("large", exact + b" "), ("exact", exact)],
                            content_length=known_length)
                self.assertEqual(calls, [
                    ("GET", ROOT + "next"),
                    ("POST", ROOT + "large/error",
                     {"errorType": "EventTooLarge", "errorMessage": "EventTooLarge"}),
                    ("GET", ROOT + "next"),
                    ("POST", ROOT + "exact/response", {"message": "Hello, Lean!"}),
                    ("GET", ROOT + "next")])

    def test_terminal_failure(self):
        for payload, status, drop in [(b'{"name":"Lean"}', 500, False),
                                      (b'{"name":"Lean"}', 202, True), (b'{}', 500, False)]:
            with self.subTest(status=status, drop=drop, payload=payload):
                calls = run([("id", payload)], post_status=status, disconnect=drop)
                self.assertEqual([x[0] for x in calls], ["GET", "POST"])

    def test_oversized_acknowledgement_ends_worker(self):
        calls = run([("id", b'{"name":"Lean"}')], ack_body=b" " * (6 * 1024 * 1024 + 1))
        self.assertEqual(calls, [("GET", ROOT + "next"),
                                 ("POST", ROOT + "id/response", {"message": "Hello, Lean!"})])

    def test_missing_or_unsafe_id(self):
        for request_id in (None, "../wrong"):
            self.assertEqual(run([(request_id, b"{}")]), [("GET", ROOT + "next")])


if __name__ == "__main__":
    unittest.main()
