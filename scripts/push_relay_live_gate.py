#!/usr/bin/env python3
"""Read-only live gate, stage 1: mobile-push capabilities shape.

Proves (against a real gateway, when one is reachable) whether the
relay-filtered pre-fix shape is gone: GET
/api/plugins/mobile-push/capabilities must return 200 with
schema=1, registration_fence=1, enabled=true, transports containing
'webpush', and a structurally valid VAPID public key (65 bytes,
0x04 prefix). Stricter than the app gate (canonical VAPID only,
authorized mode required): a pass here implies an app pass.

Security: credentials come from the environment only (never argv,
never printed): HERMES_GATE_COOKIE, HERMES_GATE_TOKEN
(X-Hermes-Session-Token), or HERMES_GATE_USER/HERMES_GATE_PASS
(basic auth). The VAPID public key value is never printed, only
its decoded length/shape. No registration, no mutation: this
script only ever sends one GET.

Exit codes: 0 = webpush-ready shape, 2 = unavailable /
relay-filtered shape (honest rejection expected in app),
3 = HTTP/auth/transport error, 4 = malformed response.

--self-test runs the verdict logic against a local stub server
(no gateway, no credentials) and exits 0 only if all cases pass.
It proves the script, NOT a live relay.
"""

import argparse
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request


def verdict(status: int, body: bytes) -> tuple[int, dict]:
    report: dict = {"http_status": status}
    if status != 200:
        report["result"] = "http_error"
        return 3, report
    try:
        data = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        report["result"] = "malformed_json"
        return 4, report
    if not isinstance(data, dict):
        report["result"] = "malformed_not_object"
        return 4, report
    transports = data.get("transports")
    modes = data.get("session_scope_modes")
    key = data.get("vapid_public_key")
    key_shape = {"present": isinstance(key, str) and bool(key)}
    if key_shape["present"]:
        # Canonical form only, matching the app gate; the re-encode
        # round-trip is slightly stricter (non-zero low bits in the
        # final char), so a pass here implies an app-gate pass.
        # (push_capabilities_gate_code: 87 chars, base64url alphabet,
        # no padding). Padded / standard-alphabet / mixed keys are
        # rejected by the app, so the probe must reject them too.
        canonical = re.fullmatch(r"[A-Za-z0-9_-]{87}", key) is not None
        key_shape["canonical_base64url"] = canonical
        try:
            if not canonical:
                raise ValueError("non-canonical vapid key encoding")
            raw = base64.b64decode(key + "=", altchars=b"-_", validate=True)
            key_shape["decoded_len"] = len(raw)
            key_shape["uncompressed_point"] = (
                len(raw) == 65
                and raw[0] == 4
                # Re-encode must round-trip: rejects a non-canonical
                # final char whose low bits are not zero.
                and base64.urlsafe_b64encode(raw).decode().rstrip("=") == key
            )
        except Exception:
            key_shape["decoded_len"] = None
            key_shape["uncompressed_point"] = False
    report.update(
        {
            "schema": data.get("schema"),
            "registration_fence": data.get("registration_fence"),
            "enabled": data.get("enabled"),
            "transports": transports if isinstance(transports, list) else None,
            "session_scope_modes": modes if isinstance(modes, list) else None,
            "vapid_public_key": key_shape,
        }
    )
    ready = (
        type(data.get("schema")) is int
        and data.get("schema") == 1
        and type(data.get("registration_fence")) is int
        and data.get("registration_fence") == 1
        and isinstance(modes, list)
        and "authorized" in modes
        and data.get("enabled") is True
        and isinstance(transports, list)
        and "webpush" in transports
        and key_shape.get("uncompressed_point") is True
    )
    report["result"] = "webpush_ready" if ready else "unavailable_or_relay_filtered"
    return (0 if ready else 2), report


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    # Credentials must never follow a redirect to another origin.
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def probe(base_url: str, profile: str | None, timeout: float) -> tuple[int, dict]:
    parsed = urllib.parse.urlparse(base_url)
    loopback = parsed.hostname in ("127.0.0.1", "localhost", "::1")
    if parsed.scheme != "https" and not (parsed.scheme == "http" and loopback):
        return 3, {"result": "insecure_base_url"}
    url = base_url.rstrip("/") + "/api/plugins/mobile-push/capabilities"
    if profile:
        from urllib.parse import quote

        url += "?profile=" + quote(profile, safe="")
    headers = {"Accept": "application/json"}
    cookie = os.environ.get("HERMES_GATE_COOKIE")
    token = os.environ.get("HERMES_GATE_TOKEN")
    user = os.environ.get("HERMES_GATE_USER")
    password = os.environ.get("HERMES_GATE_PASS")
    if cookie:
        headers["Cookie"] = cookie
    if token:
        headers["X-Hermes-Session-Token"] = token
    if user and password:
        basic = base64.b64encode(f"{user}:{password}".encode()).decode()
        headers["Authorization"] = "Basic " + basic
    request = urllib.request.Request(url, headers=headers, method="GET")
    try:
        opener = urllib.request.build_opener(_NoRedirect)
        with opener.open(request, timeout=timeout) as response:
            return verdict(response.status, response.read(65536))
    except urllib.error.HTTPError as error:
        return verdict(error.code, b"")
    except Exception as error:  # transport error: type only, no URL secrets
        return 3, {"result": "transport_error", "error_type": type(error).__name__}


def self_test() -> int:
    import threading
    from http.server import BaseHTTPRequestHandler, HTTPServer

    vapid = base64.urlsafe_b64encode(b"\x04" + b"\x01" * 64).decode().rstrip("=")
    cases = {
        "/ready": (
            200,
            {
                "schema": 1,
                "registration_fence": 1,
                "enabled": True,
                "transports": ["webpush"],
                "session_scope_modes": ["explicit", "authorized"],
                "vapid_public_key": vapid,
            },
            0,
            "webpush_ready",
        ),
        "/filtered": (
            200,
            {
                "schema": 1,
                "registration_fence": 1,
                "enabled": True,
                "transports": [],
                "vapid_public_key": vapid,
            },
            2,
            "unavailable_or_relay_filtered",
        ),
        "/missing": (404, {"detail": "not found"}, 3, "http_error"),
        "/bool-schema": (200, {"schema": True, "registration_fence": True, "enabled": True, "transports": ["webpush"], "session_scope_modes": ["authorized"], "vapid_public_key": vapid}, 2, "unavailable_or_relay_filtered"),
        "/junk-vapid": (200, {"schema": 1, "registration_fence": 1, "enabled": True, "transports": ["webpush"], "session_scope_modes": ["authorized"], "vapid_public_key": vapid + "!!$$"}, 2, "unavailable_or_relay_filtered"),
        "/padded-vapid": (200, {"schema": 1, "registration_fence": 1, "enabled": True, "transports": ["webpush"], "session_scope_modes": ["authorized"], "vapid_public_key": vapid + "="}, 2, "unavailable_or_relay_filtered"),
        "/standard-vapid": (200, {"schema": 1, "registration_fence": 1, "enabled": True, "transports": ["webpush"], "session_scope_modes": ["authorized"], "vapid_public_key": base64.b64encode(b"\x04" + b"\xfb\xff" * 32).decode().rstrip("=")}, 2, "unavailable_or_relay_filtered"),
        "/no-modes": (200, {"schema": 1, "registration_fence": 1, "enabled": True, "transports": ["webpush"], "vapid_public_key": vapid}, 2, "unavailable_or_relay_filtered"),
    }
    state = {"path": "/ready"}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802 - stdlib name
            if state["path"] == "/redirect":
                state["leaked"] = bool(self.headers.get("Cookie") or self.headers.get("Authorization"))
                self.send_response(302)
                self.send_header("Location", "/ready")
                self.end_headers()
                return
            if state.get("expect_no_creds") and (self.headers.get("Cookie") or self.headers.get("Authorization")):
                state["leaked"] = True
            status, payload, _, _ = cases[state["path"]]
            body = json.dumps(payload).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):  # keep output clean
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    failures = 0
    try:
        for path, (_, _, want_code, want_result) in cases.items():
            state["path"] = path
            code, report = probe(
                f"http://127.0.0.1:{server.server_port}", None, 5.0
            )
            ok = code == want_code and report.get("result") == want_result
            leaked = vapid in json.dumps(report)
            print(
                json.dumps(
                    {"case": path, "ok": ok and not leaked, "report": report}
                )
            )
            if not ok or leaked:
                failures += 1
        # Redirect must not be followed with credentials attached.
        # Cross-origin (second loopback port): a mutant that follows
        # the redirect reaches a valid /ready payload on the target
        # and leaks all three credential headers there, so this case
        # fails for the mutant on code, target hits, and leaked.
        target_hits = []
        redirector_hits = []

        class TargetHandler(BaseHTTPRequestHandler):
            def do_GET(self):  # noqa: N802 - stdlib name
                target_hits.append(
                    {
                        "cookie": self.headers.get("Cookie"),
                        "authorization": self.headers.get("Authorization"),
                        "x-hermes-session-token": self.headers.get(
                            "X-Hermes-Session-Token"
                        ),
                    }
                )
                status, payload, _, _ = cases["/ready"]
                body = json.dumps(payload).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):  # keep output clean
                pass

        class RedirectorHandler(BaseHTTPRequestHandler):
            def do_GET(self):  # noqa: N802 - stdlib name
                redirector_hits.append(
                    {
                        "cookie": self.headers.get("Cookie"),
                        "authorization": self.headers.get("Authorization"),
                        "x-hermes-session-token": self.headers.get(
                            "X-Hermes-Session-Token"
                        ),
                    }
                )
                self.send_response(302)
                self.send_header(
                    "Location",
                    f"http://127.0.0.1:{target_server.server_port}/target-ready",
                )
                self.end_headers()

            def log_message(self, *args):  # keep output clean
                pass

        target_server = HTTPServer(("127.0.0.1", 0), TargetHandler)
        redirector_server = HTTPServer(("127.0.0.1", 0), RedirectorHandler)
        for srv in (target_server, redirector_server):
            threading.Thread(target=srv.serve_forever, daemon=True).start()
        saved_env = {
            name: os.environ.get(name)
            for name in (
                "HERMES_GATE_COOKIE",
                "HERMES_GATE_TOKEN",
                "HERMES_GATE_USER",
                "HERMES_GATE_PASS",
            )
        }
        try:
            os.environ["HERMES_GATE_COOKIE"] = "session=selftest"
            os.environ["HERMES_GATE_TOKEN"] = "selftest-token"
            os.environ["HERMES_GATE_USER"] = "selftest-user"
            os.environ["HERMES_GATE_PASS"] = "selftest-pass"
            code, report = probe(
                f"http://127.0.0.1:{redirector_server.server_port}", None, 5.0
            )
        finally:
            for name, value in saved_env.items():
                if value is None:
                    os.environ.pop(name, None)
                else:
                    os.environ[name] = value
            target_server.shutdown()
            target_server.server_close()
            redirector_server.shutdown()
            redirector_server.server_close()
        creds = ("cookie", "authorization", "x-hermes-session-token")
        leaked = any(hit.get(c) for hit in target_hits for c in creds)
        ok = (
            code == 3
            and report.get("http_status") == 302
            and report.get("result") == "http_error"
            and len(redirector_hits) == 1
            and all(redirector_hits[0].get(c) for c in creds)
            and target_hits == []
            and leaked is False
        )
        print(
            json.dumps(
                {
                    "case": "redirect-cross-origin-302",
                    "ok": ok,
                    "target_hits": len(target_hits),
                    "leaked": leaked,
                    "report": report,
                }
            )
        )
        if not ok:
            failures += 1
        code, report = probe("http://example.com", None, 5.0)
        ok = code == 3 and report.get("result") == "insecure_base_url"
        print(json.dumps({"case": "insecure-http", "ok": ok, "report": report}))
        if not ok:
            failures += 1
    finally:
        server.shutdown()
    print(json.dumps({"self_test": "pass" if failures == 0 else "fail"}))
    return 0 if failures == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", default=os.environ.get("HERMES_LIVE_URL"))
    parser.add_argument("--profile", default=None)
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.base_url:
        parser.error("--base-url or HERMES_LIVE_URL is required")
    code, report = probe(args.base_url, args.profile, args.timeout)
    print(json.dumps(report, indent=2, sort_keys=True))
    return code


if __name__ == "__main__":
    sys.exit(main())
