"""Fail-closed APK size budget gate (baseline + tolerance, per variant).

Baseline lives in tool/apk_size_baseline.json with exact byte counts.
A variant whose baseline_bytes is null is in measure phase: the gate
reports the size but does not fail on delta. Once measured, set the
exact bytes in a reviewed PR; raising baseline/tolerance against the
base ref fails unless --allow-baseline-increase is passed explicitly
from outside the repo (workflow input/label), never from the file.
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

DEFAULT_TOLERANCE = 5 * 1024 * 1024  # 5 MiB, graphify baseline+5MB
SHRINK_FLOOR = 5 * 1024 * 1024


class BudgetError(ValueError):
    pass


def _unique_object(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise BudgetError(f"duplicate key in baseline JSON: {key}")
        obj[key] = value
    return obj


def parse_baseline(text: str) -> dict:
    try:
        data = json.loads(text, object_pairs_hook=_unique_object)
    except (json.JSONDecodeError, BudgetError) as error:
        raise BudgetError(f"baseline JSON invalid: {error}") from error
    if not isinstance(data, dict) or not isinstance(data.get("variants"), dict):
        raise BudgetError("baseline must be an object with a variants object")
    if not data["variants"]:
        raise BudgetError("baseline variants must not be empty")
    for name, entry in data["variants"].items():
        if not isinstance(entry, dict):
            raise BudgetError(f"variant {name}: entry must be an object")
        unknown = sorted(set(entry) - {"baseline_bytes", "tolerance_bytes"})
        if unknown:
            raise BudgetError(f"variant {name}: unknown field(s): {', '.join(unknown)}")
        baseline = entry.get("baseline_bytes")
        if baseline is not None and (
            not isinstance(baseline, int) or isinstance(baseline, bool) or baseline <= 0
        ):
            raise BudgetError(f"variant {name}: baseline_bytes must be a positive int or null")
        tolerance = entry.get("tolerance_bytes", DEFAULT_TOLERANCE)
        if not isinstance(tolerance, int) or isinstance(tolerance, bool) or tolerance < 0:
            raise BudgetError(f"variant {name}: tolerance_bytes must be a non-negative int")
    return data


def check_budget(sizes: dict, baseline: dict) -> list:
    """sizes: {variant: bytes}. Returns report lines; raises BudgetError."""
    variants = baseline["variants"]
    unknown = sorted(set(sizes) - set(variants))
    if unknown:
        raise BudgetError(f"unknown variant(s) not in baseline: {', '.join(unknown)}")
    lines = []
    for name in sorted(sizes):
        size = sizes[name]
        if not isinstance(size, int) or size <= 0:
            raise BudgetError(f"variant {name}: artifact size must be positive, got {size}")
        entry = variants[name]
        base = entry.get("baseline_bytes")
        tolerance = entry.get("tolerance_bytes", DEFAULT_TOLERANCE)
        if base is None:
            lines.append(f"{name}: {size} bytes (measure phase, no baseline yet)")
            continue
        delta = size - base
        lines.append(f"{name}: {size} bytes (baseline {base}, delta {delta:+d})")
        if delta > tolerance:
            raise BudgetError(
                f"variant {name}: {size} bytes exceeds baseline {base} "
                f"+ tolerance {tolerance} by {delta - tolerance} bytes"
            )
        if delta < -SHRINK_FLOOR:
            raise BudgetError(
                f"variant {name}: shrank {-delta} bytes below baseline {base}; "
                "sudden shrink means a missing .so/asset, not lean"
            )
    return lines


def check_baseline_not_raised(old: dict, new: dict, allow_increase: bool) -> list:
    lines = []
    removed = sorted(set(old["variants"]) - set(new["variants"]))
    if removed and not allow_increase:
        raise BudgetError(
            f"variant(s) removed from baseline: {', '.join(removed)} "
            "without --allow-baseline-increase"
        )
    for name, entry in sorted(new["variants"].items()):
        old_entry = old["variants"].get(name)
        if old_entry is None:
            # A brand-new variant must start in measure phase; a measured
            # baseline appearing from nowhere (rename) needs the flag.
            if entry.get("baseline_bytes") is not None and not allow_increase:
                raise BudgetError(
                    f"variant {name}: new measured baseline without "
                    "--allow-baseline-increase"
                )
            tolerance = entry.get("tolerance_bytes", DEFAULT_TOLERANCE)
            if tolerance > DEFAULT_TOLERANCE and not allow_increase:
                raise BudgetError(
                    f"variant {name}: new variant tolerance {tolerance} "
                    f"above default {DEFAULT_TOLERANCE} without "
                    "--allow-baseline-increase"
                )
            continue
        for field in ("baseline_bytes", "tolerance_bytes"):
            old_value = old_entry.get(field)
            new_value = entry.get(field)
            if field == "tolerance_bytes":
                old_value = DEFAULT_TOLERANCE if old_value is None else old_value
                new_value = DEFAULT_TOLERANCE if new_value is None else new_value
            if old_value is not None and new_value is None:
                if not allow_increase:
                    raise BudgetError(
                        f"variant {name}: {field} cleared to null "
                        "without --allow-baseline-increase"
                    )
                continue
            if old_value is None or new_value is None:
                continue
            if new_value > old_value:
                lines.append(
                    f"{name}.{field}: {old_value} -> {new_value} (+{new_value - old_value})"
                )
                if not allow_increase:
                    raise BudgetError(
                        f"variant {name}: {field} raised {old_value} -> {new_value} "
                        "without --allow-baseline-increase"
                    )
    return lines


def load_baseline_at_ref(ref: str, path: str, root: Path):
    result = subprocess.run(
        ["git", "show", f"{ref}:{path}"],
        cwd=root, capture_output=True, text=True,
    )
    if result.returncode != 0:
        # Bootstrap: the introducing PR has no baseline at base. Only a
        # resolved ref with the path absent counts; anything else fails.
        probe = subprocess.run(
            ["git", "rev-parse", "--verify", f"{ref}^{{commit}}"],
            cwd=root, capture_output=True, text=True,
        )
        if probe.returncode == 0 and "does not exist" in result.stderr or \
                probe.returncode == 0 and "exists on disk, but not in" in result.stderr:
            return None
        raise BudgetError(f"cannot read baseline at {ref}:{path}: {result.stderr.strip()}")
    return parse_baseline(result.stdout)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline-file", default="tool/apk_size_baseline.json")
    parser.add_argument("--base-ref", default=None,
                        help="git ref holding the previous baseline (gate B)")
    parser.add_argument("--allow-baseline-increase", action="store_true")
    parser.add_argument("--update", action="store_true",
                        help="write measured sizes as baseline (refused in CI)")
    parser.add_argument("--baseline-only", action="store_true",
                        help="only run gate B against --base-ref, no artifacts")
    parser.add_argument("artifacts", nargs="*",
                        help="variant=path pairs, e.g. rust-arm64-release=app.apk")
    args = parser.parse_args(argv)
    root = Path.cwd()
    try:
        baseline_path = root / args.baseline_file
        if not baseline_path.is_file():
            raise BudgetError(f"baseline file missing: {args.baseline_file}")
        baseline = parse_baseline(baseline_path.read_text(encoding="utf-8"))
        if args.base_ref:
            old = load_baseline_at_ref(args.base_ref, args.baseline_file, root)
            if old is None:
                measured = [n for n, e in baseline["variants"].items()
                            if e.get("baseline_bytes") is not None]
                if measured and not args.allow_baseline_increase:
                    raise BudgetError(
                        "bootstrap baseline must start measure-phase (null); "
                        f"measured variant(s): {', '.join(sorted(measured))}"
                    )
                print("baseline bootstrap: no baseline at base ref")
            else:
                for line in check_baseline_not_raised(old, baseline, args.allow_baseline_increase):
                    print(f"baseline increase: {line}")
        if args.baseline_only:
            print("APK size baseline gate OK")
            return 0
        if not args.artifacts:
            raise BudgetError("no artifacts given (or pass --baseline-only)")
        sizes = {}
        for spec in args.artifacts:
            if "=" not in spec:
                raise BudgetError(f"artifact must be variant=path, got {spec}")
            variant, path = spec.split("=", 1)
            if variant in sizes:
                raise BudgetError(f"duplicate artifact variant: {variant}")
            artifact = Path(path)
            if not artifact.is_file():
                raise BudgetError(f"variant {variant}: artifact missing: {path}")
            sizes[variant] = artifact.stat().st_size
        if not args.update:
            for line in check_budget(sizes, baseline):
                print(line)
        if args.update:
            if os.environ.get("CI") == "true":
                raise BudgetError("--update refused in CI; baseline changes need a reviewed PR")
            for variant, size in sizes.items():
                baseline["variants"][variant]["baseline_bytes"] = size
            baseline_path.write_text(
                json.dumps(baseline, indent=2) + "\n", encoding="utf-8")
            print(f"baseline updated in {args.baseline_file}")
    except BudgetError as error:
        print(f"APK size budget FAILED: {error}", file=sys.stderr)
        return 1
    print("APK size budget OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
