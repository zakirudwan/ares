import hashlib
import json
import re
import subprocess
import sys
import os
import stat
import tempfile
import zipfile
import unittest
from pathlib import Path

from scripts.check_apk_size_budget import (
    BudgetError,
    check_baseline_not_raised,
    check_bootstrap,
    check_budget,
    check_required,
    parse_baseline,
    validate_android_artifact,
    MAX_BASELINE_BYTES,
)

MIB = 1024 * 1024
BASE = 80 * MIB


def baseline(**variants):
    return {"variants": variants}


def entry(base=BASE, tolerance=5 * MIB):
    return {"baseline_bytes": base, "tolerance_bytes": tolerance}


class CheckBudgetTest(unittest.TestCase):
    def test_exact_baseline_passes(self):
        lines = check_budget({"arm64": BASE}, baseline(arm64=entry()))
        self.assertIn("delta +0", lines[0])

    def test_boundary_tolerance_passes(self):
        check_budget({"arm64": BASE + 5 * MIB}, baseline(arm64=entry()))

    def test_one_byte_over_fails(self):
        with self.assertRaises(BudgetError):
            check_budget({"arm64": BASE + 5 * MIB + 1}, baseline(arm64=entry()))

    def test_one_abi_over_fails_even_if_total_fine(self):
        with self.assertRaises(BudgetError):
            check_budget(
                {"arm64": BASE + 6 * MIB, "v7": BASE - 6 * MIB},
                baseline(arm64=entry(), v7=entry()),
            )

    def test_sudden_shrink_fails(self):
        with self.assertRaises(BudgetError):
            check_budget({"arm64": BASE - 6 * MIB}, baseline(arm64=entry()))

    def test_measure_phase_reports_without_failing(self):
        lines = check_budget(
            {"arm64": BASE}, baseline(arm64={"baseline_bytes": None}))
        self.assertIn("measure phase", lines[0])

    def test_unknown_variant_fails(self):
        with self.assertRaises(BudgetError):
            check_budget({"x86": BASE}, baseline(arm64=entry()))

    def test_zero_size_fails(self):
        with self.assertRaises(BudgetError):
            check_budget({"arm64": 0}, baseline(arm64=entry()))


class ParseBaselineTest(unittest.TestCase):
    def test_duplicate_key_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"variants": {"a": {}, "a": {}}}')

    def test_negative_baseline_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline(json.dumps(baseline(a=entry(base=-1))))

    def test_float_baseline_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"variants": {"a": {"baseline_bytes": 1.5}}}')

    def test_unknown_field_typo_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"variants": {"a": {"baseline_byte": 5}}}')

    def test_missing_variants_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline("{}")


class GateBTest(unittest.TestCase):
    def test_baseline_raise_without_flag_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()), baseline(a=entry(base=BASE + MIB)), False)

    def test_tolerance_raise_without_flag_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()), baseline(a=entry(tolerance=9 * MIB)), False)

    def test_raise_with_flag_reports_delta(self):
        lines = check_baseline_not_raised(
            baseline(a=entry()), baseline(a=entry(base=BASE + MIB)), True)
        self.assertIn("+1048576", lines[0])

    def test_baseline_cleared_to_null_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()), baseline(a={"baseline_bytes": None}), False)

    def test_variant_removed_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry(), b=entry()), baseline(a=entry()), False)

    def test_tolerance_field_removed_is_effective_raise(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry(tolerance=MIB)),
                baseline(a={"baseline_bytes": BASE}), False)

    def test_new_measured_variant_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()), baseline(a=entry(), b=entry()), False)

    def test_new_measure_variant_allowed(self):
        check_baseline_not_raised(
            baseline(a=entry()),
            baseline(a=entry(), b={"baseline_bytes": None}), False)

    def test_new_variant_huge_tolerance_seeding_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()),
                baseline(a=entry(), b={"baseline_bytes": None,
                                       "tolerance_bytes": 1024 * MIB}), False)

    def test_ratchet_down_allowed(self):
        check_baseline_not_raised(
            baseline(a=entry()), baseline(a=entry(base=BASE - MIB)), False)

    def test_sudden_shrink_in_baseline_json_without_flag_fails(self):
        # Editing the JSON straight down past the shrink floor hides a
        # missing .so/asset; same maintainer flag as --update shrink.
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a=entry()), baseline(a=entry(base=BASE - 6 * MIB)),
                False)
        lines = check_baseline_not_raised(
            baseline(a=entry()), baseline(a=entry(base=BASE - 6 * MIB)), True)
        self.assertIn("-6291456", lines[0])
        # Exactly at the floor is still a free ratchet.
        check_baseline_not_raised(
            baseline(a=entry()), baseline(a=entry(base=BASE - 5 * MIB)), False)


class CliTest(unittest.TestCase):
    def run_cli(self, tmp, baseline_obj, artifact_size, extra=()):
        root = Path(tmp)
        (root / "tool").mkdir(exist_ok=True)
        (root / "tool" / "apk_size_baseline.json").write_text(
            json.dumps(baseline_obj), encoding="utf-8")
        artifact = root / "app.apk"
        with open(artifact, "wb") as handle:
            handle.truncate(artifact_size)
        script = Path(__file__).with_name("check_apk_size_budget.py")
        return subprocess.run(
            [sys.executable, str(script), *extra, f"arm64={artifact}"],
            cwd=root, capture_output=True, text=True)

    def test_cli_pass_and_fail_exit_codes(self):
        with tempfile.TemporaryDirectory() as tmp:
            ok = self.run_cli(tmp, baseline(arm64=entry()), BASE)
            self.assertEqual(ok.returncode, 0, ok.stderr)
            over = self.run_cli(tmp, baseline(arm64=entry()), BASE + 6 * MIB)
            self.assertEqual(over.returncode, 1)
            self.assertIn("arm64", over.stderr)

    def test_cli_missing_artifact_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "tool").mkdir()
            (root / "tool" / "apk_size_baseline.json").write_text(
                json.dumps(baseline(arm64=entry())), encoding="utf-8")
            script = Path(__file__).with_name("check_apk_size_budget.py")
            result = subprocess.run(
                [sys.executable, str(script), "arm64=nope.apk"],
                cwd=root, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)

    def test_cli_duplicate_variant_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "tool").mkdir()
            (root / "tool" / "apk_size_baseline.json").write_text(
                json.dumps(baseline(arm64=entry())), encoding="utf-8")
            artifact = root / "app.apk"
            with open(artifact, "wb") as handle:
                handle.truncate(BASE)
            script = Path(__file__).with_name("check_apk_size_budget.py")
            result = subprocess.run(
                [sys.executable, str(script),
                 f"arm64={artifact}", f"arm64={artifact}"],
                cwd=root, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)

    def test_cli_unresolvable_base_ref_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = self.run_cli(
                tmp, baseline(arm64=entry()), BASE,
                extra=("--base-ref", "no-such-ref-xyz"))
            self.assertEqual(result.returncode, 1)


class ParseHardeningTest(unittest.TestCase):
    def test_top_level_unknown_field_fails(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"variants": {"a": {"baseline_bytes": null}}, "x": 1}')

    def test_baseline_bytes_must_be_explicit(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"variants": {"a": {"tolerance_bytes": 1}}}')

    def test_variant_name_regex(self):
        for bad in ("../a", "A", "a b", "-a", "a--b", ""):
            with self.assertRaises(BudgetError, msg=bad):
                parse_baseline(json.dumps(baseline(**{bad: {"baseline_bytes": None}})))

    def test_caps(self):
        with self.assertRaises(BudgetError):
            parse_baseline(json.dumps(baseline(a=entry(base=512 * MIB + 1))))
        parse_baseline(json.dumps(baseline(a=entry(base=512 * MIB))))
        with self.assertRaises(BudgetError):
            parse_baseline(json.dumps(baseline(a=entry(tolerance=5 * MIB + 1))))
        parse_baseline(json.dumps(baseline(a=entry(tolerance=5 * MIB))))

    def test_comment_must_be_string(self):
        with self.assertRaises(BudgetError):
            parse_baseline('{"comment": 3, "variants": {"a": {"baseline_bytes": null}}}')


class SeedingBootstrapTest(unittest.TestCase):
    def test_null_to_measured_without_flag_fails(self):
        with self.assertRaises(BudgetError):
            check_baseline_not_raised(
                baseline(a={"baseline_bytes": None}), baseline(a=entry()), False)

    def test_null_to_measured_with_flag_reports(self):
        lines = check_baseline_not_raised(
            baseline(a={"baseline_bytes": None}), baseline(a=entry()), True)
        self.assertIn("null ->", lines[0])

    def test_bootstrap_measured_without_flag_fails(self):
        with self.assertRaises(BudgetError):
            check_bootstrap(baseline(a=entry()), False)
        check_bootstrap(baseline(a=entry()), True)

    def test_bootstrap_tolerance_above_default_fails(self):
        with self.assertRaises(BudgetError):
            check_bootstrap(
                baseline(a={"baseline_bytes": None, "tolerance_bytes": 6 * MIB}), False)

    def test_bootstrap_measure_phase_ok(self):
        check_bootstrap(baseline(a={"baseline_bytes": None}), False)


class RequireTest(unittest.TestCase):
    def test_missing_required_fails_exact(self):
        with self.assertRaises(BudgetError):
            check_required(["arm64", "v7"], {"arm64": 1}, baseline(arm64=entry(), v7=entry()))

    def test_required_unknown_and_duplicate_fail(self):
        with self.assertRaises(BudgetError):
            check_required(["nope"], {"nope": 1}, baseline(arm64=entry()))
        with self.assertRaises(BudgetError):
            check_required(["arm64", "arm64"], {"arm64": 1}, baseline(arm64=entry()))


def make_apk(path, abi="arm64-v8a", manifest="AndroidManifest.xml", extra_abis=()):
    with zipfile.ZipFile(path, "w") as z:
        if manifest:
            z.writestr(manifest, b"<manifest/>")
        for a in (abi, *extra_abis):
            if a:
                z.writestr(f"lib/{a}/libx.so", b"\x7fELF" + b"0" * 100)


class UpdateValidationTest(unittest.TestCase):
    def test_zip_manifest_and_abi_required(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            good = root / "a.apk"; make_apk(good)
            validate_android_artifact("rust-arm64-release", good)
            text = root / "b.apk"; text.write_bytes(b"not a zip")
            with self.assertRaises(BudgetError):
                validate_android_artifact("rust-arm64-release", text)
            nomanifest = root / "c.apk"; make_apk(nomanifest, manifest=None)
            with self.assertRaises(BudgetError):
                validate_android_artifact("rust-arm64-release", nomanifest)
            wrong = root / "d.apk"; make_apk(wrong, abi="x86_64")
            with self.assertRaises(BudgetError):
                validate_android_artifact("rust-arm64-release", wrong)
            multi = root / "e.apk"; make_apk(multi, extra_abis=("x86_64",))
            with self.assertRaises(BudgetError):
                validate_android_artifact("upstream-arm64-v8a-release", multi)
            aab = root / "f.aab"
            with zipfile.ZipFile(aab, "w") as z:
                z.writestr("base/manifest/AndroidManifest.xml", b"x")
                z.writestr("base/lib/arm64-v8a/libx.so", b"x")
                z.writestr("base/lib/x86_64/libx.so", b"x")
            validate_android_artifact("play-aab", aab)

    def test_apk_cannot_seed_aab_baseline_and_vice_versa(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            apk = root / "a.apk"; make_apk(apk)
            with self.assertRaises(BudgetError):
                validate_android_artifact("play-aab", apk)
            aab = root / "b.aab"
            with zipfile.ZipFile(aab, "w") as z:
                z.writestr("base/manifest/AndroidManifest.xml", b"x")
                z.writestr("base/lib/arm64-v8a/libx.so", b"x")
            with self.assertRaises(BudgetError):
                validate_android_artifact("rust-arm64-release", aab)

    def test_measure_phase_still_capped(self):
        with self.assertRaises(BudgetError):
            check_budget(
                {"arm64": MAX_BASELINE_BYTES + 1},
                baseline(arm64={"baseline_bytes": None}))


class UpdateCliTest(unittest.TestCase):
    def run_update(self, tmp, baseline_obj, specs, extra=(), env=None):
        root = Path(tmp)
        (root / "tool").mkdir(exist_ok=True)
        (root / "tool" / "apk_size_baseline.json").write_text(
            json.dumps(baseline_obj), encoding="utf-8")
        script = Path(__file__).with_name("check_apk_size_budget.py")
        full_env = {k: v for k, v in os.environ.items()
                    if k not in ("CI", "GITHUB_ACTIONS")}
        full_env.update(env or {})
        return subprocess.run(
            [sys.executable, str(script), "--update", *extra, *specs],
            cwd=root, capture_output=True, text=True, env=full_env)

    def test_update_unknown_variant_clean_budget_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "a.apk"; make_apk(apk)
            r = self.run_update(tmp, baseline(arm64=entry()), [f"nope={apk}"],
                                extra=("--allow-partial-update",))
            self.assertEqual(r.returncode, 1)
            self.assertIn("unknown variant", r.stderr)
            self.assertNotIn("Traceback", r.stderr)

    def test_update_subset_requires_partial_flag(self):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "a.apk"; make_apk(apk)
            obj = baseline(arm64={"baseline_bytes": None}, v7={"baseline_bytes": None})
            r = self.run_update(tmp, obj, [f"arm64={apk}"],
                                extra=("--allow-baseline-increase",))
            self.assertEqual(r.returncode, 1)
            self.assertIn("subset", r.stderr)
            r = self.run_update(tmp, obj, [f"arm64={apk}"],
                                extra=("--allow-baseline-increase", "--allow-partial-update"))
            self.assertEqual(r.returncode, 0, r.stderr)

    def test_update_sudden_shrink_requires_flag(self):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "a.apk"; make_apk(apk)
            obj = baseline(arm64=entry(base=80 * MIB))
            r = self.run_update(tmp, obj, [f"arm64={apk}"],
                                extra=("--allow-partial-update",))
            self.assertEqual(r.returncode, 1)
            self.assertIn("shrink", r.stderr)
            r = self.run_update(
                tmp, obj, [f"arm64={apk}"],
                extra=("--allow-partial-update", "--allow-baseline-increase"))
            self.assertEqual(r.returncode, 0, r.stderr)

    def test_update_any_ci_env_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "a.apk"; make_apk(apk)
            for env in ({"CI": "false"}, {"GITHUB_ACTIONS": ""}):
                r = self.run_update(tmp, baseline(arm64={"baseline_bytes": None}),
                                    [f"arm64={apk}"],
                                    extra=("--allow-baseline-increase",), env=env)
                self.assertEqual(r.returncode, 1, env)
                self.assertIn("refused in CI", r.stderr)

    def test_update_seeding_and_overwrite_raise_require_flag(self):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "a.apk"; make_apk(apk)
            size = apk.stat().st_size
            r = self.run_update(tmp, baseline(arm64={"baseline_bytes": None}),
                                [f"arm64={apk}"])
            self.assertEqual(r.returncode, 1)
            self.assertIn("seeding", r.stderr)
            r = self.run_update(tmp, baseline(arm64=entry(base=size - 1)),
                                [f"arm64={apk}"])
            self.assertEqual(r.returncode, 1)
            self.assertIn("overwrite raise", r.stderr)
            r = self.run_update(tmp, baseline(arm64=entry(base=size + 1)),
                                [f"arm64={apk}"])
            self.assertEqual(r.returncode, 0, r.stderr)

    def test_require_cli_missing_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); (root / "tool").mkdir()
            (root / "tool" / "apk_size_baseline.json").write_text(
                json.dumps(baseline(arm64=entry(), v7=entry())), encoding="utf-8")
            apk = root / "a.apk"
            with open(apk, "wb") as h:
                h.truncate(BASE)
            script = Path(__file__).with_name("check_apk_size_budget.py")
            r = subprocess.run(
                [sys.executable, str(script), "--require", "arm64",
                 "--require", "v7", f"arm64={apk}"],
                cwd=root, capture_output=True, text=True)
            self.assertEqual(r.returncode, 1)
            self.assertIn("missing: v7", r.stderr)

    def test_baseline_file_pinned_with_base_ref(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); (root / "tool").mkdir()
            (root / "tool" / "other.json").write_text(
                json.dumps(baseline(arm64=entry())), encoding="utf-8")
            script = Path(__file__).with_name("check_apk_size_budget.py")
            r = subprocess.run(
                [sys.executable, str(script), "--baseline-only",
                 "--baseline-file", "tool/other.json", "--base-ref", "HEAD"],
                cwd=root, capture_output=True, text=True)
            self.assertEqual(r.returncode, 1)
            self.assertIn("pinned", r.stderr)


class WiringTest(unittest.TestCase):
    root = Path(__file__).resolve().parent.parent

    # Integrate21 job isolation moved signed-only from a step-level
    # HAS_RELEASE_KEYSTORE condition to the job graph: the budget
    # and checksum steps live in a publish job that `needs` the
    # isolated sign job, and the sign job itself is gated on the
    # build job's has_keystore output (all four signing secrets
    # present). A skipped or failed sign job therefore skips
    # publish (default needs semantics), so unsigned artifacts are
    # never measured or checksummed as signed. The pins below
    # prove that structure exactly; removing the needs edge, the
    # sign gate, or adding an always()/job-if escape to publish
    # must fail here, not silently weaken signed-only.
    HAS_EXPR = (
        "HAS_RELEASE_KEYSTORE: ${{ secrets.KEYSTORE_BASE64 != '' && "
        "secrets.STORE_PASSWORD != '' && secrets.KEY_PASSWORD != '' && "
        "secrets.KEY_ALIAS != '' }}")

    def read(self, rel):
        return (self.root / rel).read_text(encoding="utf-8")

    def job_block(self, y, job):
        start = y.index(f"\n  {job}:\n") + 1
        rest = y[start:]
        nxt = re.search(r"\n  [a-z][a-z0-9-]*:\n", rest[3:])
        return rest if nxt is None else rest[:nxt.start() + 3]

    def job_header(self, block):
        return block[:block.index("    steps:\n")]

    def assert_sign_gate(self, y, build_job, sign_job):
        # Build publishes has_keystore from the exact four-secret
        # expression; sign runs only when it is 'true'.
        build = self.job_block(y, build_job)
        self.assertIn(self.HAS_EXPR, build)
        self.assertIn(
            "      has_keystore: "
            "${{ steps.signing-gate.outputs.has_keystore }}\n", build)
        self.assertIn(
            'run: echo "has_keystore=$HAS_RELEASE_KEYSTORE" '
            '>> "$GITHUB_OUTPUT"', build)
        sign = self.job_block(y, sign_job)
        header = self.job_header(sign)
        self.assertIn(f"    needs: {build_job}\n", header)
        self.assertIn(
            f"    if: needs.{build_job}.outputs.has_keystore == 'true'\n",
            header)
        self.assertEqual(
            len(re.findall(r"^    if:", header, re.M)), 1, sign_job)
        self.assertNotIn("always(", sign)
        # No budget/checksum work on the sign runner.
        self.assertNotIn("check_apk_size_budget.py", sign)
        self.assertNotIn("SHA256SUMS", sign)
        return sign

    def assert_publish_signed_only(self, y, sign_job, publish_job,
                                   needles, publish_if=None):
        publish = self.job_block(y, publish_job)
        header = self.job_header(publish)
        # Publish runs only after sign succeeds: exact needs edge,
        # and no job-level if that could resurrect it past a
        # skipped/failed sign (automotive keeps its exact dispatch
        # condition, which contains no status escape).
        self.assertIn(f"    needs: {sign_job}\n", header)
        if publish_if is None:
            self.assertIsNone(
                re.search(r"^    if:", header, re.M), publish_job)
        else:
            self.assertIn(f"    if: {publish_if}\n", header)
            self.assertEqual(
                len(re.findall(r"^    if:", header, re.M)), 1,
                publish_job)
        self.assertNotIn("always(", publish)
        # Every budget/checksum needle is confined to publish:
        # its whole-workflow count equals its publish count, so a
        # copy in build/sign (measuring unsigned bytes) fails.
        for needle in needles:
            self.assertGreater(publish.count(needle), 0, needle)
            self.assertEqual(y.count(needle), publish.count(needle),
                             needle)
        return publish

    def assert_step_unconditional(self, block, step_name):
        # The budget step itself carries no step-level if: inside
        # publish it cannot be skipped while the upload proceeds.
        start = block.index(f"- name: {step_name}")
        rest = block[start:]
        nxt = rest.find("\n      - ", 1)
        step = rest if nxt < 0 else rest[:nxt]
        self.assertNotIn("\n        if:", step, step_name)
        return step

    def test_release_gates_before_upload_signed_only_and_sha(self):
        y = self.read(".github/workflows/release.yml")
        for variant in ("upstream-arm64-v8a-release", "upstream-armeabi-v7a-release",
                        "upstream-x86_64-release", "play-aab", "automotive-aab"):
            self.assertIn(f"--require {variant}", y)
        self.assertLess(y.index("--require play-aab"), y.index("Upload Play app bundle"))
        self.assertLess(y.index("--require upstream-arm64-v8a-release"),
                        y.index("Upload signed release APKs"))
        self.assertLess(y.index("--require automotive-aab"),
                        y.index("ares-automotive-play-app-bundle"))
        self.assertIn("SHA256SUMS-play", y)
        self.assertIn("SHA256SUMS-upstream", y)
        self.assertIn("cd automotive-verified && sha256sum Ares-Automotive.aab > SHA256SUMS", y)
        # Signed-only via job isolation (see class comment): sign
        # gated on has_keystore, publish needs sign, budget and
        # checksums confined to publish, budget steps unconditional.
        self.assert_sign_gate(y, "build", "sign")
        publish = self.assert_publish_signed_only(
            y, "sign", "publish",
            ("--require play-aab",
             "--require upstream-arm64-v8a-release",
             "--require upstream-armeabi-v7a-release",
             "--require upstream-x86_64-release",
             "SHA256SUMS-play", "SHA256SUMS-upstream"))
        self.assertEqual(publish.count("check_apk_size_budget.py"), 2)
        self.assert_step_unconditional(
            publish, "APK size budget (Play AAB, signed only)")
        self.assert_step_unconditional(
            publish, "APK size budget (upstream split APKs, signed only)")
        # Automotive lane: same isolation shape; sign needs the
        # unsigned build under the exact dispatch condition and
        # fails closed on missing secrets, publish needs sign.
        auto_sign = self.job_block(y, "automotive-sign")
        auto_header = self.job_header(auto_sign)
        self.assertIn("    needs: automotive-build\n", auto_header)
        self.assertIn(
            "    if: github.event_name == 'workflow_dispatch' && "
            "inputs.automotive_only\n", auto_header)
        self.assertNotIn("always(", auto_sign)
        self.assertNotIn("check_apk_size_budget.py", auto_sign)
        auto_publish = self.assert_publish_signed_only(
            y, "automotive-sign", "automotive-publish",
            ("--require automotive-aab",
             "cd automotive-verified && sha256sum "
             "Ares-Automotive.aab > SHA256SUMS"),
            publish_if="github.event_name == 'workflow_dispatch' && "
                       "inputs.automotive_only")
        self.assertEqual(
            auto_publish.count("check_apk_size_budget.py"), 1)
        self.assert_step_unconditional(
            auto_publish,
            "Verify signed artifact and bind receipt to this revision")
        # All three budget invocations are accounted for above.
        self.assertEqual(y.count("check_apk_size_budget.py"), 3)

    def test_rust_lanes_require(self):
        for rel in (".github/workflows/build-apk-rust.yml",
                    ".github/workflows/release-apk-rust.yml"):
            self.assertIn("--require rust-arm64-release", self.read(rel), rel)
        # build-apk-rust budget is signed-only: unsigned compile-proof
        # builds must never be measured against the signed variant.
        # Integrate21: that is the job graph, not a step condition --
        # sign-apk gated on has_keystore, publish-apk needs sign-apk,
        # budget + checksum confined to publish-apk.
        y = self.read(".github/workflows/build-apk-rust.yml")
        self.assert_sign_gate(y, "build-apk", "sign-apk")
        publish = self.assert_publish_signed_only(
            y, "sign-apk", "publish-apk",
            ("--require rust-arm64-release", "SHA256SUMS"))
        self.assertEqual(publish.count("check_apk_size_budget.py"), 1)
        step = self.assert_step_unconditional(
            publish, "Size budget + checksum (signed APK only)")
        self.assertIn("--require rust-arm64-release", step)
        self.assertIn("sha256sum -c SHA256SUMS", step)
        # release-apk-rust: build refuses an unsigned release
        # outright, sign needs build, publish needs sign; budget
        # and checksums confined to publish.
        r = self.read(".github/workflows/release-apk-rust.yml")
        build = self.job_block(r, "build-apk")
        self.assertIn(self.HAS_EXPR, build)
        self.assertIn(
            "      - name: Refuse unsigned Rust release\n"
            "        if: env.HAS_RELEASE_KEYSTORE != 'true'\n", build)
        refuse = build[build.index("Refuse unsigned Rust release"):]
        self.assertIn("exit 1", refuse[:400])
        sign = self.job_block(r, "sign-apk")
        sign_header = self.job_header(sign)
        self.assertIn("    needs: build-apk\n", sign_header)
        self.assertIsNone(re.search(r"^    if:", sign_header, re.M))
        self.assertNotIn("always(", sign)
        self.assertNotIn("check_apk_size_budget.py", sign)
        r_publish = self.assert_publish_signed_only(
            r, "sign-apk", "publish-apk",
            ("--require rust-arm64-release", "SHA256SUMS"))
        self.assertEqual(r_publish.count("check_apk_size_budget.py"), 1)
        r_step = self.assert_step_unconditional(
            r_publish, "Size budget + checksum (signed APK)")
        self.assertIn("--require rust-arm64-release", r_step)
        self.assertIn("sha256sum -c SHA256SUMS", r_step)
        # release provenance: tag must point at the built SHA.
        self.assertIn('--target "$GITHUB_SHA"', r)
        self.assertIn('tag $TAG points at $EXISTING, not build SHA', r)

    def test_pr_gate_b_base_script_label_and_push_before(self):
        y = self.read(".github/workflows/pr-quality.yml")
        self.assertIn("allow-baseline-increase", y)
        # Gate B reads the base SHA: checkout must fetch full history
        # and must not persist credentials.
        self.assertIn("fetch-depth: 0", y)
        # Exact count, not >=: flipping one checkout to true (or
        # adding a credential-persisting checkout) must fail.
        self.assertEqual(y.count("persist-credentials: false"), 3)
        self.assertEqual(y.count("persist-credentials:"), 3)
        # The word itself, any quoting: a fourth checkout hiding
        # behind a quoted key ("persist-credentials": true) keeps
        # both counts above green, so count every mention.
        self.assertEqual(y.count("persist-credentials"), 3)
        # Read-only workflow: no write permission in any spelling,
        # quoted values included (issues: "write" at job level
        # slipped past the unquoted pattern).
        self.assertIsNone(re.search(r":\s*['\"]?write\b", y))
        self.assertNotIn("write-all", y)
        self.assertIn("github.event.pull_request.labels", y)
        self.assertIn(
            'git show "$BASE:scripts/check_apk_size_budget.py"', y)
        self.assertIn(
            'git show "$BEFORE:scripts/check_apk_size_budget.py"', y)
        self.assertIn('BEFORE="${{ github.event.before }}"', y)
        # Push gate fails closed when before is unreachable, never
        # skips: the guard, the error, and the exit must be this exact
        # block, not an "exit 1" borrowed from elsewhere in the file.
        self.assertIn(
            'if [ -n "$BEFORE" ] && [ "$BEFORE" != '
            '"0000000000000000000000000000000000000000" ] && '
            'git cat-file -e "$BEFORE^{commit}" 2>/dev/null; then', y)
        self.assertIn(
            "              echo \"::error::push before SHA '$BEFORE' is "
            "empty, zero, or unreachable; APK budget Gate B cannot "
            "run\"\n"
            "              exit 1\n", y)

    def test_push_gate_b_label_lookup_fail_closed_slice(self):
        y = self.read(".github/workflows/pr-quality.yml")
        # Anchored trigger block: labeled AND unlabeled re-run Gate B
        # (removing the label must not leave a stale green), and the
        # PR lookup permission is read-only.
        self.assertIn(
            "  pull_request:\n"
            "    branches: [main]\n",
            y)
        self.assertIn(
            "    types: [opened, synchronize, reopened, labeled, "
            "unlabeled]\n", y)
        self.assertIn(
            "permissions:\n"
            "  contents: read\n",
            y)
        self.assertIn("  pull-requests: read\n", y)
        # Token step is separate and push-only: GH_TOKEN is defined
        # exactly once in the whole workflow, inside that step, is
        # unset before the flag output is written, and never reaches
        # the checker step (which runs PR/base scripts). Count the
        # token expression itself, not one spelling of its env line:
        # a second github.token under any name/indent must fail.
        self.assertEqual(
            y.count("          GH_TOKEN: ${{ github.token }}\n"), 1)
        self.assertEqual(y.count("github.token"), 1)
        self.assertNotIn("secrets.GITHUB_TOKEN", y)
        # Token expression family: github['token'] / github["token"]
        # spellings count too, as do secrets['GITHUB_TOKEN'] forms.
        self.assertEqual(
            len(re.findall(
                r"github\s*(?:\.\s*token|\[\s*['\"]token['\"]\s*\])", y)), 1)
        self.assertEqual(
            len(re.findall(
                r"secrets\s*(?:\.\s*GITHUB_TOKEN|"
                r"\[\s*['\"]GITHUB_TOKEN['\"]\s*\])", y)), 0)
        # Index syntax is banned outright, not just for the token:
        # github['event_name'] / secrets['...'] spellings must never
        # become a second, unpinned expression family.
        self.assertIsNone(re.search(r"\bgithub\s*\[", y))
        self.assertIsNone(re.search(r"\bsecrets\s*\[", y))
        # Whole-workflow FLAG word budget: every FLAG mention in the
        # file lives in the three pinned slices below (4 each), so
        # an assignment hiding in any other step also fails.
        self.assertEqual(len(re.findall(r"\bFLAG\b", y)), 12)
        # Split-string survivor: the word budget cannot see a name
        # built from fragments -- A=FL; B=AG; then eval /
        # declare -n / printf -v / read / export "${A}${B}=..."
        # assigns FLAG with no FLAG word anywhere (all five forms
        # verified in bash). Ban the fragments and the indirect-
        # assignment mechanisms workflow-wide; the exact-slice
        # hashes below close every other spelling (F/LAG, hex
        # escapes, substring expansion) inside the only steps
        # where FLAG lives.
        self.assertIsNone(
            re.search(r"\bFL\b|\bAG\b|['\"]FL['\"]|['\"]AG['\"]", y))
        self.assertIsNone(re.search(r"\beval\b", y))
        self.assertIsNone(re.search(
            r"\b(?:declare|typeset|local)\s+-[A-Za-z]*n[A-Za-z]*\b", y))
        self.assertIsNone(re.search(
            r"\bprintf\s+(?:-[A-Za-z]*v\b|['\"]-v['\"])", y))
        # Cross-step persistence is the only way another step could
        # reach the checker shell: GITHUB_OUTPUT is counted below,
        # and GITHUB_ENV has exactly its one TMPDIR write.
        self.assertEqual(y.count("GITHUB_ENV"), 1)
        # PATH/BASH_ENV hijack channels are banned workflow-wide:
        # a GITHUB_PATH write prepends an attacker dir to every
        # later step's PATH (python3/curl shims in the token and
        # checker steps), and BASH_ENV -- via env: or persisted
        # through the one GITHUB_ENV write -- is sourced by every
        # later bash step before its script runs. The fragment
        # bans close quote-concat spellings ("$GITHUB""_PATH",
        # 'BASH_''ENV'); \bPATH\b also closes a job/step env:
        # PATH override. None of these spellings occur legitimately.
        self.assertNotIn("GITHUB_PATH", y)
        self.assertNotIn("BASH_ENV", y)
        self.assertNotIn("_PATH", y)
        self.assertNotIn("BASH_", y)
        self.assertIsNone(re.search(r"\bPATH\b", y))
        # TMPDIR is written exactly once, by the scratch step
        # pinned byte-for-byte below.
        self.assertEqual(y.count("TMPDIR"), 1)
        # Fragment count: split-string spellings of the persistence
        # file ('GITHUB'+'_ENV', 'BASH'+'_ENV', printf 'BASH''_ENV='
        # >> "$GITHUB""_ENV") never contain GITHUB_ENV/BASH_ENV, but
        # every one still carries the _ENV fragment. Exactly one
        # _ENV in the file: the scratch step's TMPDIR write.
        self.assertEqual(y.count("_ENV"), 1)
        # Interpreter/loader hijack env, banned workflow-wide (job,
        # workflow, or step env, any quoting of the key): PYTHONPATH
        # makes the token step's python3 execute a workspace
        # sitecustomize with GH_TOKEN in env; LD_* preloads into
        # curl/python3; NODE_OPTIONS likewise for node steps. The
        # LD_ fragment also closes 'LD_'+'PRELOAD' split spellings.
        # None occur legitimately in any workflow in this repo.
        self.assertIsNone(re.search(r"\bPYTHONPATH\b", y))
        self.assertNotIn("LD_", y)
        self.assertIsNone(re.search(r"\bNODE_OPTIONS\b", y))
        self.assertNotIn("sitecustomize", y)
        self.assertNotIn("usercustomize", y)
        # defaults:/shell: replace the interpreter every later run:
        # step executes under (defaults.run.shell: python3 evil.py
        # {0} hijacks the token step itself); quoted keys included.
        self.assertIsNone(
            re.search(r"(?m)^\s*['\"]?defaults['\"]?\s*:", y))
        self.assertIsNone(re.search(r"(?m)^\s*['\"]?shell['\"]?\s*:", y))
        # Whole-context dumps exfiltrate the token/secrets into any
        # step that can print or persist them; Actions function
        # names are case-insensitive.
        self.assertIsNone(
            re.search(r"toJson\s*\(\s*(?:github|secrets)\b", y, re.I))
        # A pre-token step writing ~/.curlrc (or CURL_HOME) makes
        # the token step's curl send its Authorization header to an
        # attacker URL; banned in every spelling that names it.
        self.assertNotIn("curlrc", y)
        self.assertNotIn("CURL_HOME", y)
        # Workflow-level env sits outside every pinned slice (job
        # header through checker step), so a top-level env: block
        # -- or one appended at EOF -- reaches the token step
        # unseen: HOME=${{ github.workspace }} makes its curl
        # read a repo-committed .curlrc and exfiltrate the
        # Authorization header, PYTHONHOME redirects python3's
        # stdlib/sitecustomize into the workspace, and
        # GIT_CONFIG_* injects git config (credential helpers,
        # insteadOf rewrites) into every git invocation. Ban the
        # names workflow-wide, ban any top-level env: outright
        # (job/step env stays legal; none exists at top level
        # today, quoted keys included as with defaults:), and ban
        # pull_request_target, which runs with base-repo secrets
        # while checking out PR code, plus secrets: inherit on a
        # reusable-workflow call. None occur legitimately in any
        # workflow in this repo.
        self.assertIsNone(re.search(r"\bHOME\b", y))
        self.assertIsNone(re.search(r"\bPYTHONHOME\b", y))
        self.assertNotIn("GIT_CONFIG", y)
        self.assertNotIn("pull_request_target", y)
        self.assertIsNone(
            re.search(r"(?m)^['\"]?env['\"]?\s*:", y))
        self.assertIsNone(re.search(
            r"(?m)^\s*['\"]?secrets['\"]?\s*:\s*['\"]?inherit\b", y))
        # Job-level container:/services:/environment: sit after the
        # steps: list in YAML yet still wrap the whole job: an
        # attacker image as container: runs the token step (with
        # GH_TOKEN in env) inside attacker-controlled userspace,
        # services: adds attacker sidecars, and environment:
        # retargets deployment protection/secrets. None occur in
        # any workflow in this repo; quoted keys included.
        self.assertIsNone(re.search(
            r"(?m)^\s*['\"]?(?:container|services|environment)"
            r"['\"]?\s*:", y))
        # Structural closure, not another enumeration round: the
        # bans above name known hijack spellings, but every round
        # found one more YAML surface outside the pinned slices
        # (workflow env, EOF blocks, job container). Pin the
        # ENTIRE pr-quality.yml byte-for-byte (raw bytes, so even
        # a newline-encoding change fails): any workflow change
        # anywhere -- EOF, another job, trigger, env, container,
        # duplicate or explicit key, a comment byte -- must
        # update this pin consciously in the same reviewed
        # change. The slice pins below stay: they localize what
        # changed and keep the token/checker steps reviewable
        # without recomputing the whole-file hash.
        self.assertEqual(
            hashlib.sha256(
                (self.root / ".github/workflows/pr-quality.yml")
                .read_bytes()).hexdigest(),
            "5db10ac3356a65cb572edc7ef2f548f766e5988e61d04da65b4d932ee5256132")
        # YAML double-quoted escapes respell any banned word past
        # every substring/regex pin above (contents: "wr\u0069te"
        # is a write grant no write regex sees). No legitimate
        # \uXXXX/\xXX escape exists in this workflow.
        self.assertIsNone(re.search(r"\\[ux][0-9a-fA-F]{2,4}", y))
        # Exactly one GITHUB_OUTPUT write in the whole workflow (the
        # flag line in the token step): persisting anything else --
        # above all the token -- through step outputs must fail.
        self.assertEqual(y.count("GITHUB_OUTPUT"), 1)
        self.assertEqual(
            y.count('echo "flag=$FLAG" >> "$GITHUB_OUTPUT"'), 1)
        tok_start = y.index(
            "      - name: Gate B merged-PR label lookup (push only)\n")
        chk_start = y.index(
            "      - name: Verify README release window\n")
        self.assertLess(tok_start, chk_start)
        # Token step runs BEFORE checkout: no PR file (root json.py
        # shadowing the stdlib for python3 -c, a curl config, a
        # python3/curl shim) exists in the workspace while GH_TOKEN
        # is in env. The quality checkout is the first Checkout
        # step after the token step.
        checkout_start = y.index("      - name: Checkout\n", tok_start)
        self.assertLess(tok_start, checkout_start)
        self.assertLess(checkout_start, chk_start)
        # Scratch step exact + hash pin: the GITHUB_ENV count above
        # cannot see a content swap -- printf 'BASH_ENV=...' (or
        # 'PATH=...', or TMPDIR pointed at the workspace) into the
        # same one GITHUB_ENV write keeps the count at 1 while
        # hijacking every later step. Pin the whole slice from the
        # scratch step up to the checker step byte-for-byte; the
        # quality-slice hash below covers checkout+scratch order.
        scratch_start = y.index(
            "      - name: Configure test scratch directory\n")
        self.assertLess(checkout_start, scratch_start)
        self.assertLess(scratch_start, chk_start)
        scratch_step = y[scratch_start:chk_start]
        self.assertEqual(
            scratch_step,
            "      - name: Configure test scratch directory\n"
            "        run: |\n"
            "          mkdir -p \"$RUNNER_TEMP/ares-ci\"\n"
            "          printf 'TMPDIR=%s/ares-ci\\n' \"$RUNNER_TEMP\""
            " >> \"$GITHUB_ENV\"\n"
            "\n")
        self.assertEqual(
            hashlib.sha256(scratch_step.encode()).hexdigest(),
            "807787c527448174dcf8f0405994b880d7bbe976fbe933a187fa809ee86cb66c")
        self.assertEqual(scratch_step.count("GITHUB_ENV"), 1)
        token_step = y[tok_start:checkout_start]
        checker_step = y[chk_start:y.index(
            "      - name: Set up Flutter\n", chk_start)]
        # Contiguous quality-job pin: from the job header (env,
        # strategy, any defaults/permissions added at job level)
        # through checkout and scratch to the end of the checker
        # step, byte-for-byte. The scratch/token/checker hashes
        # below left everything before the scratch step free: an
        # inserted pre-scratch step writing GITHUB_ENV/GITHUB_PATH
        # in split-string spelling, a python3 shim, a ~/.curlrc,
        # or job-level PYTHONPATH/LD_PRELOAD/defaults.shell all
        # hijack the token step while every count stayed green.
        # One hash over the whole span closes inserted steps and
        # header edits in every spelling; the exact header assert
        # keeps the pinned env/checkout reviewable without
        # recomputing the hash. Any edit inside the span must
        # update the hash in the same reviewed change.
        quality_start = y.index("\n  quality:\n") + 1
        quality_slice = y[quality_start:y.index(
            "      - name: Set up Flutter\n", chk_start)]
        self.assertTrue(quality_slice.startswith(
            "  quality:\n"
            "    name: Analyze & Test (shard ${{ matrix.shard }}/8)\n"
            "    runs-on: ubuntu-latest\n"
            "    timeout-minutes: 60\n"
            "    env:\n"
            "      HERMES_RUST_LIB: ${{ github.workspace }}"
            "/rust/target/release/libares_rust.so\n"
            "    strategy:\n"
            "      fail-fast: false\n"
            "      matrix:\n"
            "        shard: [0, 1, 2, 3, 4, 5, 6, 7]\n"
            "\n"
            "    steps:\n"
            "      # Token step, push only, BEFORE checkout: "
            "GH_TOKEN exists ONLY\n"))
        self.assertEqual(
            hashlib.sha256(quality_slice.encode()).hexdigest(),
            "284c9163e39b99eb01e973aa31d1f6b1e701fb4daca3a31fe1a9a8b8d591b4ca")
        # Exact-slice hashes: needle/count pins cannot enumerate
        # every indirect-assignment spelling, so the two steps
        # where FLAG lives are pinned byte-for-byte. Any edit to
        # either step -- split-string grant included -- must update
        # the hash in the same reviewed change.
        self.assertEqual(
            hashlib.sha256(token_step.encode()).hexdigest(),
            "3268715ae98f7810398a50c4790db505e2931d916162762e308df7359e817fe8")
        self.assertEqual(
            hashlib.sha256(checker_step.encode()).hexdigest(),
            "ff30c7a45af100e8e545a80a396346faa0f2821eeb849deff6f11bfa4352ba39")
        # No GITHUB_ENV in the token step: writing the token there
        # would persist it into every later step (checker included)
        # despite the unset, which only clears this step's shell.
        self.assertNotIn("GITHUB_ENV", token_step)
        # Checker step carries no token in any spelling.
        for token_spelling in ("GH_TOKEN", "github.token",
                               "secrets.", "GITHUB_TOKEN"):
            self.assertNotIn(token_spelling, checker_step)
        self.assertIn(
            "          GATE_B_PUSH_FLAG: "
            "${{ steps.gate_b_label.outputs.flag }}\n", checker_step)
        needles = [
            "        if: github.event_name == 'push'\n",
            "        id: gate_b_label\n",
            "          GH_TOKEN: ${{ github.token }}\n",
            "          cd /\n",
            'FLAG=""',
            'curl -q -fsS --connect-timeout 5 --max-time 15 '
            '-H "Authorization: Bearer $GH_TOKEN"',
            "https://api.github.com/repos/$GITHUB_REPOSITORY"
            "/commits/$GITHUB_SHA/pulls?per_page=100",
            "python3 -I -c '",
            'pr.get("merged_at")',
            '(pr.get("base") or {}).get("ref") == "main"',
            'label.get("name") == "allow-baseline-increase"',
            'FLAG="--allow-baseline-increase"',
            "flag granted on push",
            "gating strictly",
            "          unset GH_TOKEN\n",
            '          echo "flag=$FLAG" >> "$GITHUB_OUTPUT"\n',
        ]
        at = -1
        for needle in needles:
            nxt = token_step.index(needle, at + 1)
            self.assertGreater(nxt, at, needle)
            at = nxt
        self.assertNotIn("|| true", token_step)
        # Shadow-module closure: exactly one python3 (isolated: -I
        # drops cwd/script-dir and PYTHON* env from sys.path, so a
        # root json.py cannot shadow the stdlib even if the step
        # moves after checkout) and exactly one curl, -q first so
        # no curl config file is read. No root *.py may exist at
        # all, and no scripts/json.py (checker sys.path[0]).
        self.assertEqual(token_step.count("python3"), 1)
        self.assertEqual(token_step.count("python3 -I -c '"), 1)
        self.assertEqual(token_step.count("curl "), 1)
        self.assertEqual(token_step.count("curl -q "), 1)
        self.assertEqual(
            [p.name for p in self.root.glob("*.py")], [])
        self.assertFalse((self.root / "scripts/json.py").exists())
        self.assertFalse((self.root / "json.py").exists())
        # FLAG assignment family: plain/append/:= (incl. ${FLAG:=..}
        # and ${FLAG=..}), printf -v, read, export/local/declare and
        # for-loop binding all assign; counting only "FLAG=" left
        # ${FLAG:=--allow-baseline-increase} after esac as a survivor.
        flag_assign = re.compile(
            r"\bFLAG\s*(?:\+?=|:=|\[)"
            r"|\bprintf\s+-v\s+['\"]?FLAG\b"
            r"|\b(?:read|mapfile|readarray)\b[^\n]*\bFLAG\b"
            r"|\bselect\s+FLAG\b"
            r"|\bgetopts\b[^\n]*\bFLAG\b"
            r"|\b(?:export|local|declare|typeset)\b[^\n]*"
            r"(?:\bFLAG\s*=|=\s*['\"]?FLAG\b)"
            r"|\bfor\s+FLAG\s+in\b")
        # Exactly two FLAG assignments in the token slice (empty,
        # then granted on proof): an extra unconditional assignment
        # after the if/else would keep every needle above green.
        self.assertEqual(len(flag_assign.findall(token_step)), 2)
        # FLAG word budget per slice: any extra mention at all --
        # mapfile/readarray/select/getopts/nameref/FLAG[0]/quoted
        # printf -v, present or future spellings -- breaks the count
        # even if the assignment family above missed its shape.
        self.assertEqual(len(re.findall(r"\bFLAG\b", token_step)), 4)
        # Checker push branch: only the allowlisted flag output is
        # consumed; anything else gates strictly. Pins inside the
        # slice cannot be satisfied by the pull_request branch.
        start = checker_step.index(
            'elif [ "${{ github.event_name }}" = "push" ]; then')
        end = checker_step.index(
            "# Fail closed: an empty/zero/unreachable", start)
        push = checker_step[start:end]
        needles = [
            'BEFORE="${{ github.event.before }}"',
            'FLAG=""',
            'case "$GATE_B_PUSH_FLAG" in',
            '--allow-baseline-increase) '
            'FLAG="--allow-baseline-increase" ;;',
            '"") ;;',
            '*) echo "::error::unexpected Gate B flag output; '
            'gating strictly" ;;',
            "esac",
            'python3 "$RUNNER_TEMP/check_apk_size_budget_base.py" '
            '--baseline-only --base-ref "$BEFORE" $FLAG',
            "python3 scripts/check_apk_size_budget.py "
            '--baseline-only --base-ref "$BEFORE" $FLAG',
        ]
        at = -1
        for needle in needles:
            nxt = push.index(needle, at + 1)
            self.assertGreater(nxt, at, needle)
            at = nxt
        self.assertNotIn("|| true", push)
        self.assertEqual(push.count("$FLAG"), 2)
        # Exactly two FLAG assignments in the push slice (empty,
        # then the allowlisted case arm): an extra assignment after
        # esac granting the flag unconditionally must fail.
        self.assertEqual(len(flag_assign.findall(push)), 2)
        self.assertEqual(len(re.findall(r"\bFLAG\b", push)), 4)
        # PR branch slice, exact needles in order + counts: the grant
        # must be the exact contains() label check, not a substring
        # lookalike, and no extra grant may hide after the fi.
        pr_start = checker_step.index(
            'if [ "${{ github.event_name }}" = "pull_request" ]; then')
        pr = checker_step[pr_start:start]
        pr_needles = [
            'BASE="${{ github.event.pull_request.base.sha }}"',
            'FLAG=""',
            'if [ "${{ contains(github.event.pull_request.labels.*.name, '
            "'allow-baseline-increase') }}\" = \"true\" ]; then",
            'FLAG="--allow-baseline-increase"',
            'git cat-file -e "$BASE:scripts/check_apk_size_budget.py"',
            'git show "$BASE:scripts/check_apk_size_budget.py"',
            'python3 "$RUNNER_TEMP/check_apk_size_budget_base.py" '
            '--baseline-only --base-ref "$BASE" $FLAG',
            'python3 scripts/check_apk_size_budget.py '
            '--baseline-only --base-ref "$BASE" $FLAG',
        ]
        at = -1
        for needle in pr_needles:
            nxt = pr.index(needle, at + 1)
            self.assertGreater(nxt, at, needle)
            at = nxt
        self.assertNotIn("|| true", pr)
        self.assertEqual(len(flag_assign.findall(pr)), 2)
        self.assertEqual(len(re.findall(r"\bFLAG\b", pr)), 4)
        self.assertEqual(pr.count("$FLAG"), 2)
        self.assertEqual(pr.count("allow-baseline-increase"), 2)
        self.assertEqual(
            pr.count("contains(github.event.pull_request.labels.*.name"), 1)

    def test_all_workflow_files_pinned_and_named(self):
        # Structural closure for the other five workflows, same
        # reasoning as the pr-quality whole-file pin: enumeration
        # bans keep finding one more YAML surface, and these
        # workflows hold the release/signing lanes. Pin every
        # workflow file byte-for-byte (raw bytes) and the exact
        # set of workflow filenames, so adding a workflow (any
        # extension, any subdirectory), renaming one, or changing
        # one byte anywhere must update this pin consciously in
        # the same reviewed change. Workflow files themselves are
        # not changed by this pin.
        workflows = self.root / ".github/workflows"
        # Every entry, not just files: an empty subdirectory, a
        # symlink (to a file, a directory, or dangling -- is_file()
        # follows links and rglob would silently skip or traverse
        # them), or a fifo/socket/device must fail, not hide beside
        # the six pinned regular files. The directories on the
        # path must not be symlinks either.
        for directory in (self.root / ".github", workflows):
            self.assertFalse(directory.is_symlink(), str(directory))
            self.assertTrue(
                stat.S_ISDIR(directory.lstat().st_mode), str(directory))
        entries = list(workflows.rglob("*"))
        for path in entries:
            self.assertFalse(path.is_symlink(), str(path))
            self.assertTrue(
                stat.S_ISREG(path.lstat().st_mode),
                f"{path}: not a regular file")
        self.assertEqual(
            {path.relative_to(workflows).as_posix() for path in entries},
            {
                "apple-typecheck.yml",
                "build-apk-rust.yml",
                "native-server.yml",
                "pr-quality.yml",
                "release-apk-rust.yml",
                "release.yml",
            },
        )
        for name, pin in {
            "apple-typecheck.yml":
                "f48334fd6ecbd10a01e47c3152c9f8e80fd2499373bf73c24f809c9c5f71cf76",
            # Integrate21: signing job isolation (build/sign/publish).
            # Integrate42: apk size report measure-only step.
            "build-apk-rust.yml":
                "926e1720946141c64d3c14715336af6b396124089e06f76a42a4e87cdf3a7fee",
            # Integrate36: dedup python pins to pyproject.
            "native-server.yml":
                "3744d5df45b09fae03d7ef976900a9f82"
                "e97fd58490b6316b9cc376ad6a13330",
            # Integrate19: top-level read-only, write at job level.
            # Integrate21: signing job isolation (build/sign/publish,
            # automotive split, linux needs sign skipped).
            "release-apk-rust.yml":
                "9ca7e04e594e259dab0975dcb62335d2"
                "9d514f5848a2330ce17e04477b6ee9cf",
            # Integrate23: linux publish split (write job without
            # checkout, linux job read-only).
            # Integrate24: rust toolchain 1.100.1 pins (pr-quality,
            # native-server, release build/linux/automotive).
            "release.yml":
                "74f72fa6d62a019a6813ce7c35a9e778"
                "c2ec0ceeef852c6120f80743af64bc9b",
            # pr-quality too, in this same table (also pinned in
            # the Gate B test): one table names every workflow.
            "pr-quality.yml":
                "5db10ac3356a65cb572edc7ef2f548f766e5988e61d04da65b4d932ee5256132",
        }.items():
            self.assertEqual(
                hashlib.sha256(
                    (workflows / name).read_bytes()).hexdigest(),
                pin,
                name,
            )

    def test_codeowners_gate_files(self):
        # Whole owner lines, not substrings: ".github/workflows/"
        # alone would still match the release.yml line below even if
        # the directory-wide rule were deleted.
        lines = self.read(".github/CODEOWNERS").splitlines()
        for path in ("/scripts/check_apk_size_budget.py",
                     "/scripts/test_check_apk_size_budget.py",
                     "/tool/apk_size_baseline.json",
                     "/.github/workflows/release.yml",
                     "/.github/workflows/pr-quality.yml",
                     "/.github/workflows/apple-typecheck.yml",
                     "/.github/dependabot.yml",
                     "/.github/workflows/",
                     "/.github/CODEOWNERS",
                     "/android/app/build.gradle.kts",
                     "/scripts/publish_github_release.py",
                     "/scripts/verify_play_bundle.py",
                     # Root/scripts Python can shadow the stdlib
                     # (root json.py vs the token step's python3 -c,
                     # scripts/json.py vs the checker): owner review.
                     "/*.py",
                     "/scripts/*.py"):
            self.assertIn(f"{path} @zakirudwan", lines)
        # Exact CODEOWNERS bytes: deleting/weakening any owner line
        # above (or adding a later override line, which wins in
        # CODEOWNERS) must update this pin consciously.
        self.assertEqual(
            hashlib.sha256(
                (self.root / ".github/CODEOWNERS")
                .read_bytes()).hexdigest(),
            "e66d2a50ceb1e2921b14acf721cf9ac32c493e192b560a369a03ceece0ab0076")

    def test_baseline_multiline_all_null_with_automotive(self):
        text = self.read("tool/apk_size_baseline.json")
        self.assertGreater(text.count("\n"), 10)
        data = parse_baseline(text)
        self.assertIn("automotive-aab", data["variants"])
        self.assertTrue(all(e["baseline_bytes"] is None
                            for e in data["variants"].values()))


if __name__ == "__main__":
    unittest.main()
