#!/usr/bin/env python3
"""Coverage gate for authored Dart code loaded by the test shards.

Phase 1 (measure): baseline floor_percent is null, so this script only
reports the merged percentage. It still fails closed when coverage data
is missing, empty, or covers zero lines after exclusions, so a broken
collection step can never look like a pass.

Phase 2 (ratchet): set floor_percent in scripts/coverage_baseline.json.
Gate A fails when pct + tolerance < floor. Gate B (with --base-baseline,
the baseline file from the PR base ref) fails when the floor was lowered
or the exclusion list changed, so the ratchet cannot be quietly undone
in the same PR that drops coverage.

Scope is authored-lib-loaded: lines in lib/ files that the shards
actually load. Generated code (flutter_rust_bridge, gen-l10n output,
*.g.dart, *.freezed.dart) is excluded via the baseline list.
"""

import argparse
import fnmatch
import json
import pathlib
import sys


class CoverageError(Exception):
    pass


def normalize(path):
    path = path.strip().replace("\\", "/")
    if "/lib/" in path:
        path = "lib/" + path.split("/lib/", 1)[1]
    elif path.startswith("./"):
        path = path[2:]
    return path


def is_excluded(path, exclusions):
    return any(fnmatch.fnmatch(path, pattern) for pattern in exclusions)


def parse_lcov(text, source, exclusions=()):
    """Return {normalized_path: {line: max_hits}} for one lcov file.

    Strict record shape (integrate7 hardening): every SF record must be
    closed by end_of_record and carry at least one DA line -- a file
    that silently contributes zero lines would shrink the denominator.
    The zero-DA rule is relaxed ONLY for paths that never enter the
    denominator anyway (excluded by the baseline, or non-lib roots):
    lcov legitimately emits empty records for generated/test files,
    and those cannot shrink the authored-lib denominator. An authored
    lib/ record with zero DA stays red.
    DA outside a record, a nested SF, or a stray end_of_record is a
    malformed artifact, never a pass.
    """
    records = {}
    current = None
    current_da = 0
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("SF:"):
            if current is not None:
                raise CoverageError(
                    f"{source}: SF record for {current!r} not closed by "
                    f"end_of_record before {line!r}")
            current = normalize(line[3:])
            if not current:
                raise CoverageError(f"{source}: empty SF path")
            current_da = 0
            records.setdefault(current, {})
        elif line.startswith("DA:"):
            if current is None:
                raise CoverageError(
                    f"{source}: DA record outside an SF record: {line!r}")
            parts = line[3:].split(",")
            if len(parts) < 2:
                raise CoverageError(f"{source}: malformed DA record: {line!r}")
            try:
                lineno = int(parts[0])
                hits = int(parts[1])
            except ValueError:
                raise CoverageError(f"{source}: malformed DA record: {line!r}")
            if lineno < 1 or hits < 0:
                raise CoverageError(
                    f"{source}: DA line/hits out of range: {line!r}")
            current_da += 1
            lines = records[current]
            # Dedupe across chunks/shards: a line hit anywhere is hit.
            if hits > lines.get(lineno, -1):
                lines[lineno] = hits
        elif line == "end_of_record":
            if current is None:
                raise CoverageError(
                    f"{source}: end_of_record without an SF record")
            if current_da == 0 and current.startswith("lib/") \
                    and not is_excluded(current, exclusions):
                raise CoverageError(
                    f"{source}: SF record for {current!r} has no DA lines; "
                    f"a zero-line file must not shrink the denominator")
            current = None
    if current is not None:
        raise CoverageError(
            f"{source}: SF record for {current!r} missing end_of_record")
    return records


def merge(records_list):
    merged = {}
    for records in records_list:
        for path, lines in records.items():
            target = merged.setdefault(path, {})
            for lineno, hits in lines.items():
                if hits > target.get(lineno, -1):
                    target[lineno] = hits
    return merged


def load_baseline(path, label):
    p = pathlib.Path(path)
    if not p.is_file():
        raise CoverageError(f"{label} baseline missing: {path}")
    try:
        data = json.loads(p.read_text())
    except (OSError, json.JSONDecodeError) as e:
        raise CoverageError(f"{label} baseline unreadable: {path}: {e}")
    if not isinstance(data, dict) or "exclusions" not in data:
        raise CoverageError(f"{label} baseline malformed: {path}")
    # Golden key set: an unknown key is a typo'd gate knob (e.g.
    # "floor" for "floor_percent") that would silently not apply.
    golden = {"exclusions", "floor_percent", "flutter", "phase",
              "scope", "tolerance_percent"}
    unknown = sorted(set(data) - golden)
    if unknown:
        raise CoverageError(
            f"{label} baseline unknown key(s) {unknown}: {path}")
    if "floor_percent" not in data:
        raise CoverageError(
            f"{label} baseline missing floor_percent: {path}")
    for key in ("flutter", "scope"):
        if key in data and not isinstance(data[key], str):
            raise CoverageError(
                f"{label} baseline {key} must be a string: {path}")
    exclusions = data["exclusions"]
    if (not isinstance(exclusions, list) or not exclusions
            or not all(isinstance(e, str) and e for e in exclusions)):
        raise CoverageError(
            f"{label} baseline exclusions must be a non-empty list of "
            f"non-empty strings: {path}")
    floor = data.get("floor_percent")
    if floor is not None and (
            isinstance(floor, bool)
            or not isinstance(floor, (int, float))
            or not 0 <= floor <= 100):
        raise CoverageError(
            f"{label} baseline floor_percent must be null or a number "
            f"in [0, 100], got {floor!r}: {path}")
    tolerance = data.get("tolerance_percent", 0.10)
    if (isinstance(tolerance, bool)
            or not isinstance(tolerance, (int, float))
            or not 0 <= tolerance <= 1):
        raise CoverageError(
            f"{label} baseline tolerance_percent must be a number in "
            f"[0, 1], got {tolerance!r}: {path}")
    phase = data.get("phase")
    if phase is not None and phase not in ("measure", "ratchet"):
        raise CoverageError(
            f"{label} baseline phase must be measure|ratchet, "
            f"got {phase!r}: {path}")
    if phase == "measure" and floor is not None:
        raise CoverageError(
            f"{label} baseline phase=measure but floor_percent set: {path}")
    if phase == "ratchet" and floor is None:
        raise CoverageError(
            f"{label} baseline phase=ratchet but floor_percent null: {path}")
    return data


def main(argv=None):
    # The CLI entry point passes no argv: resolve it here so the
    # duplicate-flag guard below sees the real command line too (it
    # used to run only for in-process callers, so a duplicated flag in
    # the workflow was silently last-wins).
    if argv is None:
        argv = sys.argv[1:]
    # allow_abbrev=False: --bas/--require must not quietly mean
    # --baseline/--require-shards (and dodge the duplicate guard).
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("lcov", nargs="+", help="lcov .info files to merge")
    parser.add_argument(
        "--baseline", default="scripts/coverage_baseline.json",
        help="coverage baseline JSON (floor + exclusions)",
    )
    parser.add_argument(
        "--base-baseline", default=None,
        help="baseline JSON from the PR base ref (gate B: no floor "
             "lowering, no exclusion changes)",
    )
    parser.add_argument(
        "--require-shards", default=None, metavar="N",
        help="require at least one lcov file per shard 0..N-1 "
             "(filenames lcov-shard<i>-*.info); a missing shard means "
             "the merged number is not ratchet-grade",
    )
    # Duplicate flags are rejected, never last-wins: a second
    # --baseline/--require-shards in a workflow edit must not quietly
    # replace the reviewed value.
    seen = {}
    for token in argv:
        flag = token.split("=", 1)[0]
        if flag in ("--baseline", "--base-baseline",
                    "--require-shards"):
            seen[flag] = seen.get(flag, 0) + 1
    dupes = sorted(f for f, n in seen.items() if n > 1)
    if dupes:
        print(f"check_coverage: duplicate flag(s) {dupes}; "
              f"refusing last-wins", file=sys.stderr)
        return 1
    args = parser.parse_args(argv)

    try:
        baseline = load_baseline(args.baseline, "current")
        exclusions = baseline["exclusions"]
        floor = baseline.get("floor_percent")
        tolerance = baseline.get("tolerance_percent", 0.10)

        if args.base_baseline:
            base = load_baseline(args.base_baseline, "base")
            if sorted(base["exclusions"]) != sorted(exclusions):
                raise CoverageError(
                    "gate B: exclusion list changed vs base baseline "
                    f"(base={sorted(base['exclusions'])} "
                    f"current={sorted(exclusions)})"
                )
            base_floor = base.get("floor_percent")
            if base_floor is not None and (floor is None or floor < base_floor):
                raise CoverageError(
                    f"gate B: floor lowered vs base baseline "
                    f"({base_floor} -> {floor})"
                )
            # Raising tolerance lowers the effective floor just as surely
            # as lowering floor_percent; gate B must catch both.
            base_tolerance = base.get("tolerance_percent", 0.10)
            if tolerance > base_tolerance:
                raise CoverageError(
                    f"gate B: tolerance raised vs base baseline "
                    f"({base_tolerance} -> {tolerance}); effective floor "
                    f"lowered"
                )
            if base.get("scope") != baseline.get("scope"):
                raise CoverageError(
                    f"gate B: scope changed vs base baseline "
                    f"({base.get('scope')!r} -> {baseline.get('scope')!r})"
                )

        if args.require_shards is not None:
            try:
                shard_count = int(args.require_shards)
            except ValueError:
                raise CoverageError(
                    f"--require-shards must be an integer, "
                    f"got {args.require_shards!r}")
            if shard_count < 1:
                raise CoverageError(
                    f"--require-shards must be >= 1, got {shard_count}; "
                    f"zero shards is not a completeness gate")
            names = [pathlib.Path(n).name for n in args.lcov]
            missing = [
                i for i in range(shard_count)
                if not any(n.startswith(f"lcov-shard{i}-") for n in names)
            ]
            if missing:
                raise CoverageError(
                    f"missing lcov artifact for shard(s) {missing} of "
                    f"{shard_count}; merged coverage would understate "
                    f"the denominator and is not ratchet-grade"
                )

        records_list = []
        for name in args.lcov:
            p = pathlib.Path(name)
            if not p.is_file():
                raise CoverageError(f"lcov file missing: {name}")
            text = p.read_text(errors="replace")
            if not text.strip():
                raise CoverageError(f"lcov file empty: {name}")
            records = parse_lcov(text, name, exclusions)
            if not records:
                raise CoverageError(f"lcov file has no SF records: {name}")
            records_list.append(records)

        merged = merge(records_list)
        total = 0
        hit = 0
        files = 0
        for path, lines in merged.items():
            # Scope is authored lib code only: test/, tool/, or any
            # other SF root never enters the denominator.
            if not path.startswith("lib/"):
                continue
            if is_excluded(path, exclusions):
                continue
            files += 1
            total += len(lines)
            hit += sum(1 for hits in lines.values() if hits > 0)
        if total == 0:
            raise CoverageError(
                "zero coverable lines after exclusions (LF=0); "
                "refusing to report a percentage"
            )
        pct = hit * 100.0 / total
        print(
            f"coverage: {hit}/{total} lines = {pct:.2f}% "
            f"across {files} authored files "
            f"(scope={baseline.get('scope', 'authored-lib-loaded')}, "
            f"flutter={baseline.get('flutter', '?')})"
        )
        if floor is None:
            print("floor_percent is null: measure phase, not blocking")
            return 0
        print(f"floor: {floor:.2f}% (tolerance {tolerance:.2f})")
        if pct + tolerance < floor:
            print(
                f"gate A FAILED: {pct:.2f}% + {tolerance:.2f} < "
                f"floor {floor:.2f}%",
                file=sys.stderr,
            )
            return 1
        print("gate A passed")
        return 0
    except CoverageError as e:
        print(f"check_coverage: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
