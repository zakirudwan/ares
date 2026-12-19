"""SSRF gate tests for the vendored push transport (send-time, pinned)."""

import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import types

# dnspython/requests live in the relay venv, not every dev python: stub the
# import surface (resolve_addresses is mocked in DNS tests anyway).
try:
    import dns.exception  # noqa: F401
except ImportError:
    _dns = types.ModuleType("dns")
    _exc = types.ModuleType("dns.exception")
    _res = types.ModuleType("dns.resolver")

    class _DnsException(Exception):
        pass

    _exc.DNSException = _DnsException
    _res.NoAnswer = type("NoAnswer", (_DnsException,), {})
    _res.NXDOMAIN = type("NXDOMAIN", (_DnsException,), {})
    _res.Resolver = object
    _dns.exception = _exc
    _dns.resolver = _res
    sys.modules.update(
        {"dns": _dns, "dns.exception": _exc, "dns.resolver": _res}
    )
try:
    import requests  # noqa: F401
except ImportError:
    _req = types.ModuleType("requests")

    class _Response:
        pass

    _req.Response = _Response
    sys.modules["requests"] = _req

from ares_push_relay import transport
from ares_push_relay.transport import Rejected, validate_endpoint


class ValidateEndpointTest(unittest.TestCase):
    def test_private_and_trick_endpoints_rejected(self):
        for endpoint in [
            "http://push.example/up",
            "https://127.0.0.1:8651/notify",
            "https://169.254.169.254/latest/meta-data",
            "https://10.0.0.1/admin",
            "https://[::1]/up",
            "https://[::ffff:127.0.0.1]/up",
            "https://2130706433/up",
            "https://0x7f000001/up",
            "https://user:pw@push.example/up",
            "https://push.example/up#frag",
            "https://push.example./up",
            "https://push.example:bad/up",
            "https:///up",
        ]:
            with self.assertRaises(Rejected, msg=endpoint):
                validate_endpoint(endpoint)

    def test_mixed_dns_answer_rejected(self):
        with mock.patch.object(
            transport,
            "resolve_addresses",
            return_value=("93.184.216.34", "192.168.1.10"),
        ):
            with self.assertRaises(Rejected):
                validate_endpoint("https://push.example/up")

    def test_public_endpoint_accepted_path_preserved(self):
        with mock.patch.object(
            transport, "resolve_addresses", return_value=("93.184.216.34",)
        ):
            target = validate_endpoint("https://push.example/up/abc?up=1")
        self.assertEqual(target.host, "push.example")
        self.assertEqual(target.port, 443)
        self.assertEqual(target.path, "/up/abc?up=1")
        self.assertEqual(target.addresses, ("93.184.216.34",))


if __name__ == "__main__":
    unittest.main()
