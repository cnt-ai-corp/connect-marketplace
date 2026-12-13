"""Tests for release.py against a local stub of the platform API.

Run: python3 deploy/connect-market/cloud/test_release.py
"""

import contextlib
import io
import json
import socket
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import release

SECRET_VALUE = "SECRET-VALUE-4f2a"
KEY = "KEY-9b7c-API"
FAST = {"interval": 0.01, "settle": 0.5, "time_limit": 5.0}


class _Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, status, payload):
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _record(self, method, body):
        stub = self.server.stub
        auth = self.headers.get("Authorization")
        with stub.lock:
            stub.requests.append((method, self.path, body, auth))
        return stub

    def do_GET(self):
        stub = self._record("GET", None)
        with stub.lock:
            item = stub.get_items.pop(0) if len(stub.get_items) > 1 else stub.get_items[0]
        if isinstance(item, int):
            # Error bodies echo the request, to prove the script never prints them.
            self._send(item, {"error": "boom", "auth": self.headers.get("Authorization")})
        else:
            self._send(200, item)

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8")) if length else None
        stub = self._record("POST", body)
        action = self.path.rsplit("/", 1)[-1]
        status = stub.post_status.get(action, 200)
        self._send(status, {"echo": body, "auth": self.headers.get("Authorization"),
                            "keys": sorted(body.get("set", {})) if body else []})


class _Stub:
    def __init__(self, get_items, post_status=None):
        self.lock = threading.Lock()
        self.get_items = list(get_items)
        self.post_status = post_status or {}
        self.requests = []
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
        self.server.stub = self
        self.url = "http://127.0.0.1:{}".format(self.server.server_address[1])
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, *exc):
        self.server.shutdown()
        self.server.server_close()

    def paths(self):
        return [(method, path) for method, path, _, _ in self.requests]


def _state(state, failure_code=None):
    body = {"state": state}
    if failure_code is not None:
        body["failureCode"] = failure_code
    return body


def _environ(url, **overrides):
    environ = {
        "CLOUD_API_URL": url,
        "CLOUD_API_KEY": KEY,
        "CONTAINER_ID": "ctr_test",
        "IMAGE": "ghcr.io/example/app:sha-1234567",
        "ENV_REQUIRED": "SECRET_KEY_BASE DATABASE_URL",
        "ENV_OPTIONAL": "CDN_HOST CONNECT_BUYER_OAUTH_CLIENT_IDS",
        "SECRET_KEY_BASE": SECRET_VALUE,
        "DATABASE_URL": "postgres://" + SECRET_VALUE,
        "CDN_HOST": "",
        "CONNECT_BUYER_OAUTH_CLIENT_IDS": "buyer-client-" + SECRET_VALUE,
    }
    environ.update(overrides)
    return environ


def _run(environ, **kwargs):
    options = dict(FAST)
    options.update(kwargs)
    out = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        code = release.release_from_env(environ, **options)
    return code, out.getvalue()


class ReleaseTests(unittest.TestCase):
    def test_missing_required_name_stops_before_any_request(self):
        with _Stub([_state("running")]) as stub:
            environ = _environ(stub.url, DATABASE_URL="", SECRET_KEY_BASE="")
            code, out = _run(environ)
        self.assertEqual(code, 1)
        self.assertIn("DATABASE_URL", out)
        self.assertIn("SECRET_KEY_BASE", out)
        self.assertEqual(stub.requests, [])

    def test_missing_infrastructure_setting_stops_before_any_request(self):
        with _Stub([_state("running")]) as stub:
            code, out = _run(_environ(stub.url, CONTAINER_ID=""))
        self.assertEqual(code, 1)
        self.assertIn("CONTAINER_ID", out)
        self.assertEqual(stub.requests, [])

    def test_env_is_sent_before_deploy_with_exact_names(self):
        with _Stub([_state("running"), _state("deploying"), _state("running")]) as stub:
            code, _ = _run(_environ(stub.url))
        self.assertEqual(code, 0)
        self.assertEqual(stub.paths()[:3], [
            ("GET", "/api/v1/containers/ctr_test"),
            ("POST", "/api/v1/containers/ctr_test/env"),
            ("POST", "/api/v1/containers/ctr_test/deploy"),
        ])
        env_body = stub.requests[1][2]
        self.assertEqual(env_body, {"set": {
            "SECRET_KEY_BASE": SECRET_VALUE,
            "DATABASE_URL": "postgres://" + SECRET_VALUE,
            "CONNECT_BUYER_OAUTH_CLIENT_IDS": "buyer-client-" + SECRET_VALUE,
        }})
        self.assertEqual(stub.requests[2][2], {"image": "ghcr.io/example/app:sha-1234567"})
        for _, _, _, auth in stub.requests:
            self.assertEqual(auth, "Bearer " + KEY)

    def test_deploying_then_running_succeeds(self):
        with _Stub([_state("running"), _state("deploying"), _state("deploying"), _state("running")]) as stub:
            code, out = _run(_environ(stub.url))
        self.assertEqual(code, 0)
        self.assertIn("Release succeeded", out)

    def test_old_running_before_deploying_is_not_success(self):
        # Long settle time: only the deploying state may end the wait here.
        with _Stub([_state("running"), _state("running"), _state("deploying"),
                    _state("running")]) as stub:
            code, _ = _run(_environ(stub.url), settle=10.0)
        self.assertEqual(code, 0)
        polls = [r for r in stub.requests if r[0] == "GET"]
        self.assertEqual(len(polls), 4)

    def test_running_for_settle_time_succeeds_without_deploying(self):
        with _Stub([_state("running")]) as stub:
            code, _ = _run(_environ(stub.url), settle=0.1)
        self.assertEqual(code, 0)

    def test_failed_state_ends_with_failure_code(self):
        with _Stub([_state("running"), _state("failed", "image_pull_failed")]) as stub:
            code, out = _run(_environ(stub.url))
        self.assertEqual(code, 1)
        self.assertIn("image_pull_failed", out)
        self.assertIn("failed", out)

    def test_502_on_poll_is_retried(self):
        with _Stub([_state("running"), _state("deploying"), 502, _state("running")]) as stub:
            code, _ = _run(_environ(stub.url))
        self.assertEqual(code, 0)
        self.assertEqual(sum(1 for r in stub.requests if r[0] == "GET"), 4)

    def test_502_on_post_deploy_is_not_retried(self):
        with _Stub([_state("running")], post_status={"deploy": 502}) as stub:
            code, out = _run(_environ(stub.url))
        self.assertEqual(code, 1)
        self.assertEqual(stub.paths().count(("POST", "/api/v1/containers/ctr_test/deploy")), 1)
        self.assertIn("HTTP 502", out)

    def test_time_limit_ends_with_code_one(self):
        with _Stub([_state("deploying")]) as stub:
            code, out = _run(_environ(stub.url), time_limit=0.2)
        self.assertEqual(code, 1)
        self.assertIn("time limit", out)

    def test_persistent_get_errors_stop_after_five_retries(self):
        with _Stub([503]) as stub:
            code, out = _run(_environ(stub.url))
        self.assertEqual(code, 1)
        self.assertEqual(sum(1 for r in stub.requests if r[0] == "GET"), 6)
        self.assertIn("6 times in a row", out)

    def test_get_4xx_is_not_retried(self):
        with _Stub([401]) as stub:
            code, out = _run(_environ(stub.url))
        self.assertEqual(code, 1)
        self.assertEqual(len(stub.requests), 1)
        self.assertIn("HTTP 401", out)

    def test_no_value_or_key_is_printed(self):
        outputs = []
        with _Stub([_state("running"), _state("deploying"), 502, _state("running")]) as stub:
            outputs.append(_run(_environ(stub.url))[1])
        with _Stub([_state("running")], post_status={"env": 400}) as stub:
            outputs.append(_run(_environ(stub.url))[1])
        with _Stub([_state("running")], post_status={"deploy": 502}) as stub:
            outputs.append(_run(_environ(stub.url))[1])
        with _Stub([_state("running"), _state("failed", "quota_exceeded")]) as stub:
            outputs.append(_run(_environ(stub.url))[1])
        with _Stub([401]) as stub:
            outputs.append(_run(_environ(stub.url))[1])
        with _Stub([_state("running")]) as stub:
            outputs.append(_run(_environ(stub.url, CONTAINER_ID=""))[1])
        for out in outputs:
            self.assertNotIn(SECRET_VALUE, out)
            self.assertNotIn(KEY, out)
            self.assertNotIn("buyer-client", out)

    def test_plain_http_other_than_loopback_is_refused(self):
        with _Stub([_state("running")]) as stub:
            code, out = _run(_environ("http://example.invalid"))
            code_local, out_local = _run(_environ(stub.url.replace("127.0.0.1", "localhost")))
        self.assertEqual(code, 1)
        self.assertIn("https://", out)
        self.assertEqual(code_local, 1)
        self.assertEqual(stub.requests, [])

    def test_unreachable_host_stops_with_code_one(self):
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        code, out = _run(_environ("http://127.0.0.1:{}".format(port)))
        self.assertEqual(code, 1)
        self.assertIn("GET container failed", out)


if __name__ == "__main__":
    unittest.main()
