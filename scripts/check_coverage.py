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
    """Parse one lcov file.

    Return (records, warnings, pending): records is
    {normalized_path: {line: max_hits}}; warnings is a list of
    human-readable strings the caller prints as the warning list;
    pending is a list of authored-record anomalies that only the
    post-merge check can settle (see resolve_pending).

    Strict record shape (integrate7 hardening, integrate8 LF/LH):
    every SF record must be closed by end_of_record. DA/LF/LH outside
    a record, a nested SF, a stray end_of_record, or a duplicated or
    malformed LF/LH is a malformed artifact, never a pass. LF (lines
    found) and LH (lines hit), when present, must agree with the
    record's distinct DA lines for authored lib/ files: LF below the
    DA count, LH above LF, or LH below the DA hit count is corrupt on
    its face. LF above the DA count, LH above the DA hit count, and
    a zero-DA authored record without an explicit LF:0 may be a
    truncated shard record, so they are pending: another shard's
    record for the same file can rescue them post-merge, otherwise
    they are red. A zero-DA authored record is legitimate only with
    LF:0 (and LH:0 when present) -- a file with no coverable lines --
    and is listed as a warning so the empty denominator contribution
    stays visible. Zero-DA records for excluded or non-lib paths stay
    relaxed (they never enter the denominator); their LF/LH mismatch
    is a warning, not red. A DA record missing LF or LH is a warning:
    the DA lines still count, but the artifact is not fully formed.
    """
    records = {}
    warnings = []
    pending = []
    current = None
    current_da = {}
    current_lf = None
    current_lh = None

    def authored(path):
        return path.startswith("lib/") and not is_excluded(path, exclusions)

    def summary_value(line, label):
        raw = line[3:].strip()
        try:
            value = int(raw)
        except ValueError:
            raise CoverageError(
                f"{source}: malformed {label} record: {line!r}")
        if value < 0 or str(value) != raw:
            raise CoverageError(
                f"{source}: malformed {label} record: {line!r}")
        return value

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
            current_da = {}
            current_lf = None
            current_lh = None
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
            if hits > current_da.get(lineno, -1):
                current_da[lineno] = hits
            lines = records[current]
            # Dedupe across chunks/shards: a line hit anywhere is hit.
            if hits > lines.get(lineno, -1):
                lines[lineno] = hits
        elif line.startswith("LF:") or line.startswith("LH:"):
            label = line[:2]
            if current is None:
                raise CoverageError(
                    f"{source}: {label} record outside an SF record: "
                    f"{line!r}")
            if (current_lf if label == "LF" else current_lh) is not None:
                raise CoverageError(
                    f"{source}: duplicate {label} record for "
                    f"{current!r}: {line!r}")
            value = summary_value(line, label)
            if label == "LF":
                current_lf = value
            else:
                current_lh = value
        elif line == "end_of_record":
            if current is None:
                raise CoverageError(
                    f"{source}: end_of_record without an SF record")
            da_count = len(current_da)
            hit_count = sum(1 for h in current_da.values() if h > 0)
            lf, lh = current_lf, current_lh
            if lf is not None and lh is not None and lh > lf:
                raise CoverageError(
                    f"{source}: SF record for {current!r} has LH:{lh} "
                    f"above LF:{lf}")
            if authored(current):
                if da_count == 0:
                    if lf == 0 and lh in (None, 0):
                        warnings.append(
                            f"{source}: authored {current!r} has no DA "
                            f"lines (LF:0); contributes no coverable lines")
                    else:
                        pending.append({
                            "path": current, "source": source,
                            "kind": "zero-da", "lf": lf, "lh": lh,
                            "da": 0, "hits": 0,
                        })
                else:
                    if lf is None or lh is None:
                        missing = "/".join(
                            label for label, v in (("LF", lf), ("LH", lh))
                            if v is None)
                        warnings.append(
                            f"{source}: authored {current!r} is missing "
                            f"{missing}; DA lines counted as-is")
                    if lf is not None and lf < da_count:
                        raise CoverageError(
                            f"{source}: SF record for {current!r} has "
                            f"LF:{lf} below its {da_count} DA lines")
                    if lh is not None and lh < hit_count:
                        raise CoverageError(
                            f"{source}: SF record for {current!r} has "
                            f"LH:{lh} below its {hit_count} hit DA lines")
                    if (lf is not None and lf > da_count) or \
                            (lh is not None and lh > hit_count):
                        pending.append({
                            "path": current, "source": source,
                            "kind": "summary", "lf": lf, "lh": lh,
                            "da": da_count, "hits": hit_count,
                        })
            else:
                if da_count and ((lf is not None and lf != da_count)
                                 or (lh is not None and lh != hit_count)):
                    warnings.append(
                        f"{source}: non-authored {current!r} LF/LH "
                        f"({lf}/{lh}) disagrees with its DA lines "
                        f"({da_count}/{hit_count}); excluded from the "
                        f"denominator either way")
            current = None
    if current is not None:
        raise CoverageError(
            f"{source}: SF record for {current!r} missing end_of_record")
    return records, warnings, pending


def resolve_pending(pending, merged):
    """Settle pending authored anomalies against the merged records.

    A truncated/empty shard record is rescued when another shard's
    record for the same file supplies the missing lines/hits, so the
    merged denominator is whole; the rescue is returned as a warning
    for the warning list. Anything still short post-merge is red: the
    denominator would silently shrink. Returns warning strings.
    """
    warnings = []
    for item in pending:
        lines = merged.get(item["path"], {})
        merged_da = len(lines)
        merged_hits = sum(1 for h in lines.values() if h > 0)
        lf, lh = item["lf"], item["lh"]
        rescued = merged_da > 0 \
            and (lf is None or merged_da >= lf) \
            and (lh is None or merged_hits >= lh)
        # A zero-DA record with no LF at all is rescued by any DA
        # lines for the file; with LF>0 the merged record must reach
        # that LF (handled above).
        if rescued:
            warnings.append(
                f"{item['source']}: authored {item['path']!r} record "
                f"was short (DA={item['da']} LF={lf} LH={lh}) but the "
                f"merged record has {merged_da} DA lines "
                f"({merged_hits} hit); rescued post-merge")
            continue
        if item["kind"] == "zero-da":
            raise CoverageError(
                f"{item['source']}: SF record for {item['path']!r} has "
                f"no DA lines and no LF:0 (LF={lf} LH={lh}); a "
                f"zero-line authored file must declare LF:0, and no "
                f"other shard supplied its lines")
        raise CoverageError(
            f"{item['source']}: SF record for {item['path']!r} declares "
            f"LF={lf} LH={lh} but carries only {item['da']} DA lines "
            f"({item['hits']} hit), and the merged record "
            f"({merged_da} DA, {merged_hits} hit) does not reach it; "
            f"truncated coverage must not shrink the denominator")
    return warnings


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
        warnings = []
        pending = []
        for name in args.lcov:
            p = pathlib.Path(name)
            if not p.is_file():
                raise CoverageError(f"lcov file missing: {name}")
            text = p.read_text(errors="replace")
            if not text.strip():
                raise CoverageError(f"lcov file empty: {name}")
            records, file_warnings, file_pending = parse_lcov(
                text, name, exclusions)
            if not records:
                raise CoverageError(f"lcov file has no SF records: {name}")
            records_list.append(records)
            warnings.extend(file_warnings)
            pending.extend(file_pending)

        merged = merge(records_list)
        warnings.extend(resolve_pending(pending, merged))
        if warnings:
            print(
                f"check_coverage: {len(warnings)} warning(s):",
                file=sys.stderr)
            for warning in warnings:
                print(f"check_coverage: warning: {warning}",
                      file=sys.stderr)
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
