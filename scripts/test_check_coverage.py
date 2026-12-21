"""Mutant fixtures for scripts/check_coverage.py (gates 2A-2D).

2A gate A: pct + tolerance < floor is red; inside tolerance is green;
   floor null (measure phase) never blocks on percentage.
2B gate B: lowering the floor vs the base baseline is red; changing
   the exclusion list vs base is red; raising the floor is green.
2C fail-closed: missing, empty, record-less, or LF=0 lcov is red.
2D merge: duplicate DA lines across shard files dedupe (hit anywhere
   counts), and generated paths (rust bridge, gen-l10n, *.g.dart,
   *.freezed.dart) are excluded from the denominator.
A1-A15 (integrate7 hardening mutants): require-shards >= 1, duplicate
   flags rejected (never last-wins, incl. through the real CLI),
   abbreviated flags rejected, strict record shape, golden baseline
   key set. (A7 flipped in integrate8: zero-DA authored with LF:0 is
   legitimate, see A19.)
A16-A23 (integrate8, all through the real CLI with anchored stderr):
   LF/LH validation, zero-DA authored only with LF:0, post-merge
   rescue of a short shard record, and the printed warning list.
C12-C13: workflow invocation golden + single-flag/positive-shard pin.
"""

import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

from scripts import check_coverage

EXCLUSIONS = [
    "lib/src/rust/**",
    "lib/l10n/app_localizations*.dart",
    "**/*.g.dart",
    "**/*.freezed.dart",
]


def lcov(path, hits):
    lines = [f"SF:{path}"]
    lines += [f"DA:{i + 1},{h}" for i, h in enumerate(hits)]
    lines += [f"LF:{len(hits)}", f"LH:{sum(1 for h in hits if h > 0)}",
              "end_of_record"]
    return "\n".join(lines) + "\n"


class CheckCoverageTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, text):
        p = self.dir / name
        p.write_text(text)
        return str(p)

    def baseline(self, name="baseline.json", floor=None, exclusions=None,
                 tolerance=0.10, scope="authored-lib-loaded"):
        return self.write(name, json.dumps({
            "floor_percent": floor,
            "tolerance_percent": tolerance,
            "phase": "measure" if floor is None else "ratchet",
            "scope": scope,
            "flutter": "3.44.0",
            "exclusions": EXCLUSIONS if exclusions is None else exclusions,
        }))

    def run_gate(self, files, baseline, base=None, require_shards=None):
        argv = [*files, "--baseline", baseline]
        if base:
            argv += ["--base-baseline", base]
        if require_shards is not None:
            argv += ["--require-shards", str(require_shards)]
        return check_coverage.main(argv)

    # 2A -----------------------------------------------------------------
    def test_gate_a_below_floor_minus_tolerance_is_red(self):
        # 50% covered, floor 60: 50 + 0.10 < 60.
        f = self.write("a.info", lcov("lib/a.dart", [1, 0]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=60.0)), 1)

    def test_gate_a_inside_tolerance_is_green(self):
        # 999/1000 = 99.90%, floor 100: 99.90 + 0.10 !< 100.
        f = self.write("a.info", lcov("lib/a.dart", [1] * 999 + [0]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=100.0)), 0)

    def test_gate_a_just_outside_tolerance_is_red(self):
        # 998/1000 = 99.80%, floor 100: 99.80 + 0.10 < 100.
        f = self.write("a.info", lcov("lib/a.dart", [1] * 998 + [0, 0]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=100.0)), 1)

    def test_measure_phase_null_floor_never_blocks_on_pct(self):
        f = self.write("a.info", lcov("lib/a.dart", [0, 0]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=None)), 0)

    # 2B -----------------------------------------------------------------
    def test_gate_b_floor_lowered_vs_base_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0)
        current = self.baseline("cur.json", floor=70.0)
        self.assertEqual(self.run_gate([f], current, base), 1)

    def test_gate_b_floor_removed_vs_base_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0)
        current = self.baseline("cur.json", floor=None)
        self.assertEqual(self.run_gate([f], current, base), 1)

    def test_gate_b_exclusions_changed_vs_base_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0)
        current = self.baseline(
            "cur.json", floor=80.0,
            exclusions=EXCLUSIONS + ["lib/hard_to_test/**"],
        )
        self.assertEqual(self.run_gate([f], current, base), 1)

    def test_gate_b_floor_raised_vs_base_is_green(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0)
        current = self.baseline("cur.json", floor=90.0)
        self.assertEqual(self.run_gate([f], current, base), 0)

    def test_gate_b_tolerance_raised_vs_base_is_red(self):
        # Raising tolerance lowers the effective floor (floor - tol).
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0, tolerance=0.10)
        current = self.baseline("cur.json", floor=80.0, tolerance=0.50)
        self.assertEqual(self.run_gate([f], current, base), 1)

    def test_gate_b_tolerance_lowered_vs_base_is_green(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0, tolerance=0.50)
        current = self.baseline("cur.json", floor=80.0, tolerance=0.10)
        self.assertEqual(self.run_gate([f], current, base), 0)

    def test_gate_b_scope_changed_vs_base_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1, 1]))
        base = self.baseline("base.json", floor=80.0)
        current = self.baseline(
            "cur.json", floor=80.0, scope="lib-plus-tests")
        self.assertEqual(self.run_gate([f], current, base), 1)

    # 2C -----------------------------------------------------------------
    def test_missing_lcov_is_red(self):
        self.assertEqual(
            self.run_gate([str(self.dir / "nope.info")], self.baseline()), 1)

    def test_empty_lcov_is_red(self):
        f = self.write("empty.info", "")
        self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_recordless_lcov_is_red(self):
        f = self.write("junk.info", "TN:\nend_of_record\n")
        self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_zero_lines_after_exclusions_is_red(self):
        f = self.write(
            "gen.info", lcov("lib/src/rust/frb_generated.dart", [1, 1]))
        self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_missing_baseline_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        self.assertEqual(
            self.run_gate([f], str(self.dir / "nope.json")), 1)

    # 2D -----------------------------------------------------------------
    def test_merge_dedupes_da_and_excludes_generated(self):
        shard1 = self.write("s1.info", "".join([
            lcov("lib/a.dart", [1, 0, 0]),
            lcov("lib/src/rust/api/foo.dart", [0, 0]),
            lcov("lib/l10n/app_localizations.dart", [0]),
            lcov("lib/l10n/app_localizations_de.dart", [0]),
            lcov("lib/model.g.dart", [0]),
            lcov("lib/model.freezed.dart", [0]),
        ]))
        # Same file, line 2 hit here: merged a.dart = 2/3, not 2/6.
        shard2 = self.write("s2.info", lcov("lib/a.dart", [0, 5, 0]))
        # Floor 66.6: passes only if dedupe + exclusions are correct
        # (66.67% real; 33% without dedupe, far less without exclusions).
        self.assertEqual(
            self.run_gate([shard1, shard2], self.baseline(floor=66.6)), 0)
        self.assertEqual(
            self.run_gate([shard1, shard2], self.baseline(floor=66.8)), 1)


    # 2E baseline validation + lib-only scope + shard completeness -----
    def test_invalid_baseline_values_are_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        for label, kwargs in [
            ("floor string", {"floor": "80"}),
            ("floor over 100", {"floor": 101}),
            ("floor negative", {"floor": -1}),
            ("floor bool", {"floor": True}),
            ("tolerance negative", {"tolerance": -0.1}),
            ("tolerance over 1", {"tolerance": 5}),
            ("tolerance string", {"tolerance": "0.1"}),
            ("exclusions empty", {"exclusions": []}),
            ("exclusions not list", {"exclusions": "lib/**"}),
        ]:
            with self.subTest(label=label):
                bad = self.baseline("bad.json", **kwargs)
                self.assertEqual(self.run_gate([f], bad), 1)

    def test_non_lib_sf_never_enters_denominator(self):
        # test/ file fully uncovered must not drag the percentage down.
        f = self.write("a.info", "".join([
            lcov("lib/a.dart", [1, 1]),
            lcov("test/a_test.dart", [0, 0, 0, 0]),
            lcov("tool/gen.dart", [0]),
        ]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=100.0)), 0)

    def test_only_non_lib_sf_is_red_lf0(self):
        f = self.write("a.info", lcov("test/a_test.dart", [1, 1]))
        self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_require_shards_missing_shard_is_red(self):
        files = [
            self.write(f"lcov-shard{i}-chunk0.info",
                       lcov("lib/a.dart", [1]))
            for i in range(7)  # shard 7 missing of 8
        ]
        self.assertEqual(
            self.run_gate(files, self.baseline(), require_shards=8), 1)

    def test_require_shards_all_present_is_green(self):
        files = [
            self.write(f"lcov-shard{i}-chunk0.info",
                       lcov("lib/a.dart", [1]))
            for i in range(8)
        ]
        self.assertEqual(
            self.run_gate(files, self.baseline(), require_shards=8), 0)


    # A1-A11 hardening mutants ------------------------------------------
    def test_a1_require_shards_zero_is_red(self):
        f = self.write("lcov-shard0-chunk0.info", lcov("lib/a.dart", [1]))
        self.assertEqual(
            self.run_gate([f], self.baseline(), require_shards=0), 1)

    def test_a2_require_shards_negative_is_red(self):
        f = self.write("lcov-shard0-chunk0.info", lcov("lib/a.dart", [1]))
        self.assertEqual(
            self.run_gate([f], self.baseline(), require_shards=-3), 1)

    def test_a3_require_shards_non_integer_is_red(self):
        f = self.write("lcov-shard0-chunk0.info", lcov("lib/a.dart", [1]))
        self.assertEqual(
            self.run_gate([f], self.baseline(), require_shards="8.0"), 1)

    def test_a4_duplicate_baseline_flag_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        base = self.baseline()
        argv = [f, "--baseline", base, "--baseline", base]
        self.assertEqual(check_coverage.main(argv), 1)

    def test_a5_duplicate_require_shards_flag_is_red(self):
        f = self.write("lcov-shard0-chunk0.info", lcov("lib/a.dart", [1]))
        argv = [f, "--baseline", self.baseline(),
                "--require-shards", "8", "--require-shards=1"]
        self.assertEqual(check_coverage.main(argv), 1)

    def test_a6_duplicate_base_baseline_flag_is_red(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        base = self.baseline()
        argv = [f, "--baseline", base,
                "--base-baseline", base, "--base-baseline", base]
        self.assertEqual(check_coverage.main(argv), 1)

    def test_a7_sf_without_da_lf0_beside_valid_record_is_green(self):
        # Flipped in integrate8 (was red): an authored file with no
        # coverable lines declares LF:0 and contributes nothing; the
        # zero-DA record without LF:0 stays red (a20).
        f = self.write("a.info", "".join([
            lcov("lib/a.dart", [1, 1]),
            "SF:lib/b.dart\nLF:0\nLH:0\nend_of_record\n",
        ]))
        self.assertEqual(self.run_gate([f], self.baseline()), 0)

    def test_a8_da_outside_sf_record_is_red(self):
        f = self.write("a.info", "DA:1,1\n" + lcov("lib/a.dart", [1]))
        self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_a9_unclosed_sf_record_is_red(self):
        for label, text in [
            ("eof", "SF:lib/a.dart\nDA:1,1\n"),
            ("nested sf", "SF:lib/a.dart\nDA:1,1\n"
                          "SF:lib/b.dart\nDA:1,1\nend_of_record\n"),
            ("stray end", "end_of_record\n" + lcov("lib/a.dart", [1])),
        ]:
            with self.subTest(label=label):
                f = self.write("a.info", text)
                self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_a10_da_out_of_range_is_red(self):
        for label, da in [("line 0", "DA:0,1"), ("negative hits", "DA:1,-1")]:
            with self.subTest(label=label):
                f = self.write(
                    "a.info",
                    f"SF:lib/a.dart\n{da}\nend_of_record\n")
                self.assertEqual(self.run_gate([f], self.baseline()), 1)

    def test_a12_zero_da_relaxed_only_for_excluded_or_non_lib(self):
        # Empty records for generated (excluded) and test/ (non-lib)
        # files cannot shrink the authored denominator: green beside a
        # valid record. An authored lib/ zero-DA record stays red (a7).
        f = self.write("a.info", "".join([
            lcov("lib/a.dart", [1, 1]),
            "SF:lib/src/rust/frb_generated.dart\nLF:0\nend_of_record\n",
            "SF:lib/model.g.dart\nLF:0\nend_of_record\n",
            "SF:test/a_test.dart\nLF:0\nend_of_record\n",
            "SF:tool/gen.dart\nLF:0\nend_of_record\n",
        ]))
        self.assertEqual(self.run_gate([f], self.baseline(floor=100.0)), 0)
        # Excluded-only still has zero coverable lines: red LF=0.
        g = self.write(
            "gen.info",
            "SF:lib/src/rust/frb_generated.dart\nLF:0\nend_of_record\n")
        self.assertEqual(self.run_gate([g], self.baseline()), 1)

    def _cli(self, argv):
        root = pathlib.Path(__file__).resolve().parent.parent
        return subprocess.run(
            [sys.executable, str(root / "scripts/check_coverage.py"), *argv],
            capture_output=True, text=True, cwd=root)

    def test_a13_cli_duplicate_flag_is_red(self):
        # Through the real CLI (main() with argv=None): the duplicate
        # guard must see sys.argv, not only in-process argv.
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        base = self.baseline()
        proc = self._cli([f, "--baseline", base, "--baseline", base])
        self.assertNotEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("duplicate", proc.stderr)

    def test_a14_cli_abbreviated_flag_is_red(self):
        # allow_abbrev=False: --basel must not mean --baseline, and an
        # abbreviated duplicate must not dodge the guard either.
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        base = self.baseline()
        for argv in ([f, "--basel", base],
                     [f, "--baseline", base, "--basel", base],
                     [f, "--baseline", base, "--require", "1"]):
            with self.subTest(argv=argv):
                proc = self._cli(argv)
                self.assertNotEqual(
                    proc.returncode, 0, proc.stdout + proc.stderr)

    def test_a15_cli_clean_invocation_is_green(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        proc = self._cli([f, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)

    # A16-A23: LF/LH + zero-DA + rescue + warnings, via the real CLI
    # with anchored stderr lines (a warning/error borrowed from
    # elsewhere in the output must not satisfy these).
    def test_a16_lf_above_da_unrescued_is_red(self):
        f = self.write("a.info",
                       "SF:lib/a.dart\nDA:1,1\nDA:2,0\n"
                       "LF:3\nLH:1\nend_of_record\n")
        proc = self._cli([f, "--baseline", self.baseline()])
        self.assertNotEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn(
            "declares LF=3 LH=1 but carries only 2 DA lines (1 hit)",
            proc.stderr)

    def test_a17_lh_mismatch_is_red(self):
        for label, text, needle in [
            ("lh above hits unrescued",
             "SF:lib/a.dart\nDA:1,1\nDA:2,0\nLF:2\nLH:2\n"
             "end_of_record\n",
             "declares LF=2 LH=2 but carries only 2 DA lines (1 hit)"),
            ("lh below hits",
             "SF:lib/a.dart\nDA:1,1\nDA:2,1\nLF:2\nLH:1\n"
             "end_of_record\n",
             "has LH:1 below its 2 hit DA lines"),
            ("lf below da",
             "SF:lib/a.dart\nDA:1,1\nDA:2,0\nLF:1\nLH:1\n"
             "end_of_record\n",
             "has LF:1 below its 2 DA lines"),
            ("lh above lf",
             "SF:lib/a.dart\nDA:1,1\nLF:1\nLH:2\nend_of_record\n",
             "has LH:2 above LF:1"),
        ]:
            with self.subTest(label=label):
                f = self.write("a.info", text)
                proc = self._cli([f, "--baseline", self.baseline()])
                self.assertNotEqual(
                    proc.returncode, 0, proc.stdout + proc.stderr)
                self.assertIn(needle, proc.stderr)

    def test_a18_malformed_duplicate_outside_lf_lh_is_red(self):
        for label, text, needle in [
            ("malformed lf",
             "SF:lib/a.dart\nDA:1,1\nLF:one\nend_of_record\n",
             "malformed LF record: 'LF:one'"),
            ("negative lh",
             "SF:lib/a.dart\nDA:1,1\nLH:-1\nend_of_record\n",
             "malformed LH record: 'LH:-1'"),
            ("duplicate lf",
             "SF:lib/a.dart\nDA:1,1\nLF:1\nLF:1\nLH:1\n"
             "end_of_record\n",
             "duplicate LF record for 'lib/a.dart'"),
            ("lf outside record",
             "LF:1\n" + lcov("lib/a.dart", [1]),
             "LF record outside an SF record: 'LF:1'"),
        ]:
            with self.subTest(label=label):
                f = self.write("a.info", text)
                proc = self._cli([f, "--baseline", self.baseline()])
                self.assertNotEqual(
                    proc.returncode, 0, proc.stdout + proc.stderr)
                self.assertIn(needle, proc.stderr)

    def test_a19_zero_da_authored_lf0_green_with_warning_listed(self):
        f = self.write("a.info", "".join([
            lcov("lib/a.dart", [1, 1]),
            "SF:lib/b.dart\nLF:0\nLH:0\nend_of_record\n",
        ]))
        proc = self._cli([f, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("check_coverage: 1 warning(s):", proc.stderr)
        self.assertIn(
            "check_coverage: warning: ", proc.stderr)
        self.assertIn(
            "authored 'lib/b.dart' has no DA lines (LF:0)", proc.stderr)

    def test_a20_zero_da_authored_without_lf0_is_red(self):
        for label, record in [
            ("no lf", "SF:lib/b.dart\nend_of_record\n"),
            ("lf above zero", "SF:lib/b.dart\nLF:4\nLH:0\n"
                              "end_of_record\n"),
            ("lh without lf0", "SF:lib/b.dart\nLF:0\nLH:1\n"
                               "end_of_record\n"),
        ]:
            with self.subTest(label=label):
                f = self.write("a.info", "".join([
                    lcov("lib/a.dart", [1, 1]), record]))
                proc = self._cli([f, "--baseline", self.baseline()])
                self.assertNotEqual(
                    proc.returncode, 0, proc.stdout + proc.stderr)
                # LH:1 above LF:0 is caught by the LH>LF check first.
                self.assertTrue(
                    "has no DA lines and no LF:0" in proc.stderr
                    or "has LH:1 above LF:0" in proc.stderr,
                    proc.stderr)

    def test_a21_post_merge_rescue_zero_da_shard(self):
        shard1 = self.write("s1.info", "".join([
            lcov("lib/a.dart", [1, 1]),
            "SF:lib/b.dart\nLF:2\nLH:1\nend_of_record\n",
        ]))
        shard2 = self.write("s2.info", lcov("lib/b.dart", [1, 0]))
        proc = self._cli([shard1, shard2, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("rescued post-merge", proc.stderr)
        self.assertIn("authored 'lib/b.dart' record was short", proc.stderr)

    def test_a22_post_merge_rescue_short_summary_shard(self):
        shard1 = self.write(
            "s1.info",
            "SF:lib/a.dart\nDA:1,1\nLF:3\nLH:2\nend_of_record\n")
        shard2 = self.write("s2.info", lcov("lib/a.dart", [1, 1, 0]))
        proc = self._cli([shard1, shard2, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("rescued post-merge", proc.stderr)
        # Same short shard alone stays red (a16 shape, anchored here
        # so the rescue cannot be a blanket LF/LH bypass).
        proc = self._cli([shard1, "--baseline", self.baseline()])
        self.assertNotEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("does not reach it", proc.stderr)

    def test_a23_missing_lf_lh_warns_and_clean_record_is_silent(self):
        f = self.write("a.info",
                       "SF:lib/a.dart\nDA:1,1\nDA:2,0\nend_of_record\n")
        proc = self._cli([f, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn(
            "authored 'lib/a.dart' is missing LF/LH", proc.stderr)
        g = self.write("b.info", lcov("lib/a.dart", [1, 0]))
        proc = self._cli([g, "--baseline", self.baseline()])
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertNotIn("warning", proc.stderr)

    def test_a11_baseline_golden_keys(self):
        f = self.write("a.info", lcov("lib/a.dart", [1]))
        good = json.loads(pathlib.Path(self.baseline()).read_text())
        for label, mutate in [
            ("unknown key", lambda d: d.update({"floor": 80})),
            ("missing floor_percent", lambda d: d.pop("floor_percent")),
            ("scope not string", lambda d: d.update({"scope": 3})),
        ]:
            with self.subTest(label=label):
                data = dict(good)
                mutate(data)
                bad = self.write("bad.json", json.dumps(data))
                self.assertEqual(self.run_gate([f], bad), 1)


class CoverageWorkflowCouplingTest(unittest.TestCase):
    """Ratchet transition needs TWO flips in one commit: floor+phase in
    the baseline AND continue-on-error off in the workflow. Either flip
    alone leaves a gate that looks active but cannot block (or blocks
    before a floor exists). Pin the coupling (integrate6 audit)."""

    def test_baseline_phase_matches_workflow_blocking(self):
        root = pathlib.Path(__file__).resolve().parent.parent
        baseline = json.loads(
            (root / "scripts/coverage_baseline.json").read_text())
        workflow = (root / ".github/workflows/pr-quality.yml").read_text()
        # Isolate the coverage job block: from its header to the next
        # top-level job (two-space indent key), not the rest of file.
        start = workflow.index("\n  coverage:\n") + 1
        rest = workflow[start:]
        lines = rest.splitlines(keepends=True)
        block = [lines[0]]
        for line in lines[1:]:
            if line.startswith("  ") and not line.startswith("    ") \
                    and line.strip().endswith(":"):
                break
            block.append(line)
        job = "".join(block)
        # Job-level continue-on-error only (four-space indent), never a
        # step-level key or a comment containing the string. In ratchet
        # phase NO continue-on-error may appear anywhere in the job.
        non_blocking = any(
            line == "    continue-on-error: true\n" for line in block)
        coe_lines = [line for line in block
                     if "continue-on-error" in line
                     and not line.lstrip().startswith("#")]
        # The gate must actually run: invocation anchored at a run-line
        # start (not echo/comment), baseline and shard requirement
        # pinned, no bypasses in any spelling.
        self.assertRegex(
            job, r"(?m)^\s+python3 scripts/check_coverage\.py\b")
        self.assertIn("--baseline scripts/coverage_baseline.json", job)
        self.assertIn("--require-shards 8", job)
        self.assertNotIn("||", job)
        self.assertNotRegex(job, r"if:\s*(\$\{\{\s*)?false")
        if baseline["floor_percent"] is None:
            self.assertEqual(baseline["phase"], "measure")
            self.assertTrue(
                non_blocking,
                "measure phase must stay non-blocking until a floor lands")
            self.assertIn("measure phase, non-blocking", job)
            self.assertEqual(
                coe_lines, ["    continue-on-error: true\n"],
                "measure phase: exactly the job-level key, no step-level")
        else:
            # PR-B blocking state (integrate14): green runs proved
            # the 79.5 floor, so the job blocks. No
            # continue-on-error anywhere in the job (job- or
            # step-level), and the name says ratchet/blocking.
            self.assertEqual(baseline["phase"], "ratchet")
            self.assertEqual(baseline["floor_percent"], 79.5)
            self.assertEqual(baseline["tolerance_percent"], 0.1)
            self.assertEqual(baseline["scope"], "authored-lib-loaded")
            self.assertEqual(
                baseline["exclusions"],
                [
                    "lib/src/rust/**",
                    "lib/l10n/app_localizations*.dart",
                    "**/*.g.dart",
                    "**/*.freezed.dart",
                ],
                "exactly the four pinned exclusions, in order")
            self.assertFalse(
                non_blocking,
                "ratchet phase must block: no job-level "
                "continue-on-error")
            self.assertEqual(
                coe_lines, [],
                "ratchet phase: no continue-on-error at any level")
            self.assertIn("name: Coverage (ratchet, blocking)", job)
            self.assertNotIn("measure phase, non-blocking", job)

    def _coverage_job(self):
        root = pathlib.Path(__file__).resolve().parent.parent
        workflow = (root / ".github/workflows/pr-quality.yml").read_text()
        start = workflow.index("\n  coverage:\n") + 1
        lines = workflow[start:].splitlines(keepends=True)
        block = [lines[0]]
        for line in lines[1:]:
            if line.startswith("  ") and not line.startswith("    ") \
                    and line.strip().endswith(":"):
                break
            block.append(line)
        return "".join(block)

    def test_c12_workflow_invocation_is_golden(self):
        job = self._coverage_job()
        golden = (
            "          python3 scripts/check_coverage.py coverage/*.info \\\n"
            "            --baseline scripts/coverage_baseline.json \\\n"
            "            --require-shards 8 $base_args\n"
        )
        self.assertIn(golden, job)

    def test_c13_workflow_flags_single_and_shards_positive(self):
        job = self._coverage_job()
        for flag in ("--baseline", "--base-baseline", "--require-shards"):
            self.assertLessEqual(
                job.count(flag), 1, f"{flag} appears more than once")
        import re
        m = re.search(r"--require-shards (\d+)", job)
        self.assertIsNotNone(m)
        self.assertGreaterEqual(int(m.group(1)), 1)


if __name__ == "__main__":
    unittest.main()
