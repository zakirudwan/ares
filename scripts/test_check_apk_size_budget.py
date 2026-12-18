import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from scripts.check_apk_size_budget import (
    BudgetError,
    check_baseline_not_raised,
    check_budget,
    parse_baseline,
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


if __name__ == "__main__":
    unittest.main()
