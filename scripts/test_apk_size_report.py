import json
import tempfile
import unittest
import zipfile
from pathlib import Path

from tool.apk_size_report import build_report, main

BASELINE = {"variants": {"rust-arm64-release": {"baseline_bytes": None,
                                                "tolerance_bytes": 5242880}}}


def make_apk(path: Path, extra=()):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("AndroidManifest.xml", b"<manifest/>" * 10)
        z.writestr("lib/arm64-v8a/libares_rust.so", b"\x7fELF" + b"x" * 5000)
        z.writestr("classes.dex", b"dex" * 1000)
        z.writestr("assets/a.txt", b"hello" * 100)
        z.writestr("META-INF/MANIFEST.MF", b"Manifest-Version: 1.0\n")
        for name, data in extra:
            z.writestr(name, data)


class ApkSizeReportTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.apk = self.root / "app.apk"
        make_apk(self.apk)
        self.baseline = self.root / "baseline.json"
        self.baseline.write_text(json.dumps(BASELINE))

    def tearDown(self):
        self.tmp.cleanup()

    def test_categories_exact_and_overhead(self):
        r = build_report("rust-arm64-release", "unsigned", self.apk, self.baseline)
        cats = {c["category"]: c for c in r["categories"]}
        with zipfile.ZipFile(self.apk) as z:
            infos = {i.filename: i for i in z.infolist()}
        self.assertEqual(cats["lib/arm64-v8a/"]["compressed_bytes"],
                         infos["lib/arm64-v8a/libares_rust.so"].compress_size)
        self.assertEqual(cats["classes*.dex"]["entries"], 1)
        self.assertEqual(r["zip_overhead_bytes"],
                         r["total_bytes"] - sum(i.compress_size for i in infos.values()))
        self.assertIsNone(r["delta_bytes"])
        self.assertIsNone(r["variance_pct"])
        self.assertFalse(r["comparable_to_baseline"])
        self.assertIsNone(r["host_rss"])

    def test_signed_baseline_delta(self):
        data = {"variants": {"rust-arm64-release": {"baseline_bytes": 1000,
                                                    "tolerance_bytes": 5}}}
        self.baseline.write_text(json.dumps(data))
        r = build_report("rust-arm64-release", "signed", self.apk, self.baseline,
                         host_rss_kb=123, host_rss_label="runner")
        self.assertTrue(r["comparable_to_baseline"])
        self.assertEqual(r["delta_bytes"], r["total_bytes"] - 1000)
        self.assertEqual(r["host_rss"]["kind"], "host-proxy")

    def test_unknown_variant_and_bad_zip_fail(self):
        out = [str(self.root / "o.json"), str(self.root / "o.md")]
        self.assertEqual(main(["--variant", "nope", "--signing", "unsigned",
                               "--apk", str(self.apk), "--baseline", str(self.baseline),
                               "--out-json", out[0], "--out-md", out[1]]), 2)
        bad = self.root / "bad.apk"
        bad.write_bytes(b"not zip")
        self.assertEqual(main(["--variant", "rust-arm64-release", "--signing", "unsigned",
                               "--apk", str(bad), "--baseline", str(self.baseline),
                               "--out-json", out[0], "--out-md", out[1]]), 2)

    def test_extra_abis_reported_not_rejected(self):
        # CI regression: --target-platform android-arm64 still packages
        # plugin jniLibs for other ABIs; measure-only must report them.
        multi = self.root / "multi.apk"
        make_apk(multi, extra=[("lib/armeabi-v7a/libx.so", b"x" * 100),
                               ("lib/x86_64/libx.so", b"x" * 100)])
        r = build_report("rust-arm64-release", "unsigned", multi, self.baseline)
        self.assertEqual(r["abis"], ["arm64-v8a", "armeabi-v7a", "x86_64"])

    def test_duplicate_entries_flagged_and_deterministic(self):
        dup = self.root / "dup.apk"
        make_apk(dup, extra=[("assets/a.txt", b"again")])
        r1 = build_report("rust-arm64-release", "unsigned", dup, self.baseline)
        r2 = build_report("rust-arm64-release", "unsigned", dup, self.baseline)
        self.assertEqual(r1["duplicate_entries"], ["assets/a.txt"])
        self.assertEqual(json.dumps(r1, sort_keys=True), json.dumps(r2, sort_keys=True))


if __name__ == "__main__":
    unittest.main()
