"""Drive the native hello executable against a scripted HTTP Runtime API."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer, ThreadingHTTPServer
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
BIN_DIR = REPO / ".lake/build/bin"
ROOT = "/2018-06-01/runtime/invocation/"


def run(events, *, executable="hello", post_status=202, disconnect=False, content_length=False,
        ack_body=b"", extra_env=None, invocation_ids=(), post_headers=None):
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
            for value in invocation_ids:
                self.send_header("Lambda-Runtime-Invocation-Id", value)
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
            if post_headers is not None:
                post_headers.append(self.headers.get("Lambda-Runtime-Invocation-Id"))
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
            env.update(extra_env or {})
            proc = subprocess.run([BIN_DIR / executable], env=env, capture_output=True, timeout=30)
        finally:
            server.shutdown()
            thread.join()
    assert proc.returncode != 0, "fatal protocol failures must terminate"
    return calls


class RuntimeTests(unittest.TestCase):
    def test_dynamodb_item_api(self):
        item = {"id": "demo", "value": 'Lean says "hello" — こんにちは'}

        def event(method, item_id, body=None, *, encoded=False):
            return json.dumps({
                "version": "2.0",
                "routeKey": f"{method} /items/{{id}}",
                "pathParameters": {"id": item_id},
                "body": body,
                "isBase64Encoded": encoded,
            }).encode()

        cases = [
            ("missing", event("GET", "demo"), 404, {"message": "Item not found."}),
            ("write", event("PUT", "demo", json.dumps({"value": item["value"]})), 200, item),
            ("read", event("GET", "demo"), 200, item),
            ("invalid", event("PUT", "demo", '{"value":7}'), 400,
             {"message": "Send a JSON body with a string value."}),
            ("encoded", event("PUT", "demo", "e30=", encoded=True), 400,
             {"message": "Send a JSON body as text."}),
            ("too-large", event("PUT", "demo", json.dumps({"value": "x" * 16385})), 413,
             {"message": "Value exceeds 16 KiB."}),
            ("bad-id", event("GET", "x" * 129), 400,
             {"message": "Item ID must be between 1 and 128 UTF-8 bytes."}),
            ("rejected", event("GET", "rejected"), 502, {"message": "Storage request failed."}),
            ("invalid-reply", event("GET", "invalid-reply"), 502,
             {"message": "Storage request failed."}),
        ]
        with tempfile.TemporaryDirectory() as directory:
            stub = Path(directory) / "curl"
            shutil.copyfile(REPO / "tests/dynamodb-curl-stub.py", stub)
            stub.chmod(0o755)
            calls = iter(run(
                [(name, payload) for name, payload, _, _ in cases],
                executable="itemapi",
                extra_env={
                    "PATH": os.pathsep.join([directory, str(Path(sys.executable).parent), os.environ["PATH"]]),
                    "REAL_CURL": shutil.which("curl"),
                    "DYNAMODB_TABLE_NAME": "TestItems",
                    "AWS_REGION": "us-east-1",
                    "AWS_ACCESS_KEY_ID": "TEST_ACCESS_KEY",
                    "AWS_SECRET_ACCESS_KEY": "TEST_SECRET",
                    "AWS_SESSION_TOKEN": "TEST_TOKEN",
                },
            ))
            self.assertEqual(json.loads((stub.parent / "requests.json").read_text()), [
                ["GetItem", "demo"], ["PutItem", "demo"], ["GetItem", "demo"],
                ["GetItem", "rejected"], ["GetItem", "invalid-reply"],
            ])
        poll = ("GET", ROOT + "next")
        for request_id, _, status, body in cases:
            with self.subTest(request_id=request_id):
                self.assertEqual(next(calls), poll)
                method, path, response = next(calls)
                self.assertEqual((method, path), ("POST", ROOT + request_id + "/response"))
                self.assertEqual(response["statusCode"], status)
                self.assertEqual(response["headers"], {"content-type": "application/json"})
                self.assertIs(response["isBase64Encoded"], False)
                self.assertEqual(json.loads(response["body"]), body)
        self.assertEqual(list(calls), [poll])

    def test_http_api_proxy_responses(self):
        fixture = REPO / "tests/apigateway-event.json"
        event = json.loads(fixture.read_bytes())
        cases = [
            ("named", event, 200, "Hello, Lambda!"),
            ("default", {key: value for key, value in event.items()
                         if key != "queryStringParameters"}, 200, "Hello, Lean!"),
            ("blank", dict(event, queryStringParameters={"name": " "}),
             400, "The name query parameter must not be blank."),
            ("version", dict(event, version="1.0"),
             400, "Expected an HTTP API payload version 2.0."),
        ]
        calls = iter(run([(name, json.dumps(payload).encode()) for name, payload, _, _ in cases],
                         executable="apigateway"))
        poll = ("GET", ROOT + "next")
        for request_id, _, status, message in cases:
            with self.subTest(request_id=request_id):
                self.assertEqual(next(calls), poll)
                method, path, response = next(calls)
                self.assertEqual((method, path), ("POST", ROOT + request_id + "/response"))
                self.assertEqual(response, {
                    "statusCode": status,
                    "headers": {"content-type": "application/json"},
                    "isBase64Encoded": False,
                    "body": json.dumps({"message": message}, separators=(",", ":")),
                })
        self.assertEqual(list(calls), [poll])

    def test_warm_reuse(self):
        calls = run([("first", b'{"name":"Lean"}'), ("bad", b"{"), ("last", b'{"name":"again"}')])
        poll = ("GET", ROOT + "next")
        self.assertEqual(calls, [
            poll, ("POST", ROOT + "first/response", {"message": "Hello, Lean!"}),
            poll, ("POST", ROOT + "bad/error", {"errorType": "InvalidEvent", "errorMessage": "InvalidEvent"}),
            poll, ("POST", ROOT + "last/response", {"message": "Hello, again!"}), poll])

    def test_invocation_id_echo(self):
        seen = []
        run([("ok", b'{"name":"Lean"}'), ("bad", b"{")],
            invocation_ids=["inv-1"], post_headers=seen)
        self.assertEqual(seen, ["inv-1", "inv-1"])

    def test_invocation_id_not_echoed(self):
        for ids in ([], ["a b"], ["one", "two"]):  # absent, invalid, duplicated
            with self.subTest(ids=ids):
                seen = []
                run([("ok", b'{"name":"Lean"}')], invocation_ids=ids, post_headers=seen)
                self.assertEqual(seen, [None])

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

    def test_kept_alive_chunked_api(self):
        connections, calls = [], []
        events = iter([("a", b'{"name":"Lean"}'), ("b", b'{"name":"again"}')])

        class Api(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                pass

            def setup(self):
                super().setup()
                connections.append(self.client_address)

            def do_GET(self):
                calls.append(("GET", self.client_address))
                event = next(events, None)
                if event is None:
                    self.send_error(503)
                    return
                request_id, payload = event
                self.send_response(200)
                self.send_header("Lambda-Runtime-Aws-Request-Id", request_id)
                self.send_header("Lambda-Runtime-Deadline-Ms", "800")
                self.send_header("Lambda-Runtime-Invoked-Function-Arn", "arn:test")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for byte in payload:
                    self.wfile.write(b"1\r\n" + bytes([byte]) + b"\r\n")
                    self.wfile.flush()
                self.wfile.write(b"0\r\n\r\n")

            def do_POST(self):
                calls.append(("POST", self.client_address, json.loads(
                    self.rfile.read(int(self.headers["Content-Length"])))))
                self.send_response(202)
                self.send_header("Content-Length", "0")
                self.end_headers()

        with ThreadingHTTPServer(("127.0.0.1", 0), Api) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                env = dict(os.environ, AWS_LAMBDA_RUNTIME_API=f"localhost:{server.server_port}")
                subprocess.run([BIN_DIR / "hello"], env=env, capture_output=True, timeout=30)
            finally:
                server.shutdown()
                thread.join()
        self.assertEqual([call[0] for call in calls], ["GET", "POST", "GET", "POST", "GET"])
        self.assertEqual([call[2] for call in calls if call[0] == "POST"],
                         [{"message": "Hello, Lean!"}, {"message": "Hello, again!"}])
        # Each POST opens a connection, and the following poll reuses it.
        ports = [call[1] for call in calls]
        self.assertEqual(ports[1], ports[2])
        self.assertEqual(ports[3], ports[4])
        self.assertEqual(len(connections), 3)

    def test_unanswered_post_ends_worker_after_15_seconds(self):
        release = threading.Event()
        posts = []

        class Api(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                pass

            def do_GET(self):
                payload = b'{"name":"Lean"}'
                self.send_response(200)
                self.send_header("Lambda-Runtime-Aws-Request-Id", "slow")
                self.send_header("Lambda-Runtime-Deadline-Ms", "800")
                self.send_header("Lambda-Runtime-Invoked-Function-Arn", "arn:test")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def do_POST(self):
                posts.append(self.path)
                release.wait(40)
                self.close_connection = True

        with ThreadingHTTPServer(("127.0.0.1", 0), Api) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                env = dict(os.environ, AWS_LAMBDA_RUNTIME_API=f"127.0.0.1:{server.server_port}")
                started = time.monotonic()
                proc = subprocess.run([BIN_DIR / "hello"], env=env, capture_output=True, timeout=30)
                elapsed = time.monotonic() - started
            finally:
                release.set()
                server.shutdown()
                thread.join()
        self.assertNotEqual(proc.returncode, 0)
        self.assertGreaterEqual(elapsed, 14)
        self.assertLess(elapsed, 20)
        self.assertEqual(posts, [ROOT + "slow/response"])


if __name__ == "__main__":
    unittest.main()
