"""Fail-closed APK size budget gate (baseline + tolerance, per variant).

Baseline lives in tool/apk_size_baseline.json with exact byte counts.
A variant whose baseline_bytes is null is in measure phase: the gate
reports the size but does not fail on delta (measure-only, gate not
active for that variant). Seeding null -> measured, raising, clearing
or removing a baseline all need the maintainer flag. Once measured, set the
exact bytes in a reviewed PR; raising baseline/tolerance against the
base ref fails unless --allow-baseline-increase is passed explicitly
from outside the repo (workflow input/label), never from the file.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

DEFAULT_BASELINE_FILE = "tool/apk_size_baseline.json"
DEFAULT_TOLERANCE = 5 * 1024 * 1024  # 5 MiB, graphify baseline+5MB
SHRINK_FLOOR = 5 * 1024 * 1024
MAX_BASELINE_BYTES = 512 * 1024 * 1024
MAX_TOLERANCE_BYTES = DEFAULT_TOLERANCE
VARIANT_NAME_RE = re.compile(r"^[a-z0-9]+(?:[-_][a-z0-9]+)*$")
CI_ENV_VARS = ("CI", "GITHUB_ACTIONS", "CONTINUOUS_INTEGRATION", "GITLAB_CI",
               "CIRCLECI", "JENKINS_URL", "TF_BUILD", "BUILDKITE")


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
    if not isinstance(data, dict):
        raise BudgetError("baseline must be an object with a variants object")
    unknown_top = sorted(set(data) - {"comment", "variants"})
    if unknown_top:
        raise BudgetError(f"unknown top-level field(s): {', '.join(unknown_top)}")
    if "comment" in data and not isinstance(data["comment"], str):
        raise BudgetError("comment must be a string")
    if not isinstance(data.get("variants"), dict):
        raise BudgetError("baseline must be an object with a variants object")
    if not data["variants"]:
        raise BudgetError("baseline variants must not be empty")
    for name, entry in data["variants"].items():
        if len(name) > 64 or not VARIANT_NAME_RE.match(name):
            raise BudgetError(f"invalid variant name: {name!r}")
        if not isinstance(entry, dict):
            raise BudgetError(f"variant {name}: entry must be an object")
        unknown = sorted(set(entry) - {"baseline_bytes", "tolerance_bytes"})
        if unknown:
            raise BudgetError(f"variant {name}: unknown field(s): {', '.join(unknown)}")
        if "baseline_bytes" not in entry:
            raise BudgetError(f"variant {name}: baseline_bytes is required (null = measure phase)")
        baseline = entry["baseline_bytes"]
        if baseline is not None and (
            not isinstance(baseline, int) or isinstance(baseline, bool)
            or baseline <= 0 or baseline > MAX_BASELINE_BYTES
        ):
            raise BudgetError(
                f"variant {name}: baseline_bytes must be null or a positive int "
                f"<= {MAX_BASELINE_BYTES}")
        tolerance = entry.get("tolerance_bytes", DEFAULT_TOLERANCE)
        if (not isinstance(tolerance, int) or isinstance(tolerance, bool)
                or tolerance < 0 or tolerance > MAX_TOLERANCE_BYTES):
            raise BudgetError(
                f"variant {name}: tolerance_bytes must be an int in "
                f"[0, {MAX_TOLERANCE_BYTES}]")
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
        if not isinstance(size, int) or isinstance(size, bool) or size <= 0:
            raise BudgetError(f"variant {name}: artifact size must be positive, got {size}")
        if size > MAX_BASELINE_BYTES:
            # Measure phase is not a blank cheque: an artifact above the
            # seeding cap can never become a baseline, so fail now.
            raise BudgetError(
                f"variant {name}: artifact size {size} exceeds cap "
                f"{MAX_BASELINE_BYTES}")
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
            if old_value is None and new_value is not None:
                # null (measure phase) -> measured is seeding a baseline;
                # it needs the same explicit maintainer flag as a raise.
                lines.append(f"{name}.{field}: null -> {new_value}")
                if not allow_increase:
                    raise BudgetError(
                        f"variant {name}: {field} seeded null -> {new_value} "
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
            if (field == "baseline_bytes"
                    and old_value - new_value > SHRINK_FLOOR):
                # A sudden shrink edited straight into the baseline JSON
                # hides a missing .so/asset exactly like the --update
                # shrink; same maintainer flag required. Small ratchets
                # down stay free.
                lines.append(
                    f"{name}.{field}: {old_value} -> {new_value} "
                    f"(-{old_value - new_value})"
                )
                if not allow_increase:
                    raise BudgetError(
                        f"variant {name}: {field} shrank {old_value} -> "
                        f"{new_value} without --allow-baseline-increase"
                    )
    return lines


def check_bootstrap(new: dict, allow_increase: bool) -> list:
    """Bootstrap (no baseline at base) is only valid measure-phase: every
    variant null and tolerance at/below default, unless the maintainer
    flag is passed explicitly from outside the repo."""
    lines = []
    for name, entry in sorted(new["variants"].items()):
        if entry.get("baseline_bytes") is not None:
            lines.append(f"{name}.baseline_bytes: bootstrap -> {entry['baseline_bytes']}")
            if not allow_increase:
                raise BudgetError(
                    "bootstrap baseline must start measure-phase (null); "
                    f"measured variant: {name} without --allow-baseline-increase")
        tolerance = entry.get("tolerance_bytes", DEFAULT_TOLERANCE)
        if tolerance > DEFAULT_TOLERANCE and not allow_increase:
            raise BudgetError(
                f"variant {name}: bootstrap tolerance {tolerance} above "
                f"default {DEFAULT_TOLERANCE} without --allow-baseline-increase")
    return lines


def check_required(required, present, baseline=None) -> None:
    seen = set()
    for name in required or []:
        if len(name) > 64 or not VARIANT_NAME_RE.match(name):
            raise BudgetError(f"invalid --require variant name: {name!r}")
        if name in seen:
            raise BudgetError(f"duplicate --require variant: {name}")
        seen.add(name)
        if baseline is not None and name not in baseline["variants"]:
            raise BudgetError(f"required variant not in baseline: {name}")
    missing = sorted(seen - set(present))
    if missing:
        raise BudgetError(f"required variant(s) missing: {', '.join(missing)}")


_ABI_TOKENS = (("arm64-v8a", "arm64-v8a"), ("armeabi-v7a", "armeabi-v7a"),
               ("x86_64", "x86_64"), ("arm64", "arm64-v8a"))


def validate_android_artifact(variant: str, path: Path) -> None:
    """--update only accepts a real Android package: a ZIP carrying an
    AndroidManifest and native libs for the variant's ABI. A renamed
    text file must never become a measured baseline."""
    try:
        with zipfile.ZipFile(path) as archive:
            names = archive.namelist()
    except (zipfile.BadZipFile, OSError) as error:
        raise BudgetError(f"variant {variant}: artifact is not a ZIP/APK/AAB: {error}") from error
    # APK and AAB are different packages: an APK (root manifest) must
    # never seed an AAB baseline and vice versa.
    if "aab" in variant:
        if "base/manifest/AndroidManifest.xml" not in names:
            raise BudgetError(
                f"variant {variant}: AAB must carry "
                "base/manifest/AndroidManifest.xml")
    elif "AndroidManifest.xml" not in names:
        raise BudgetError(
            f"variant {variant}: APK must carry root AndroidManifest.xml")
    abis = set()
    for name in names:
        match = re.match(r"(?:base/)?lib/([^/]+)/[^/]+\.so$", name)
        if match:
            abis.add(match.group(1))
    if not abis:
        raise BudgetError(f"variant {variant}: no lib/<abi>/*.so in artifact")
    expected = next((abi for token, abi in _ABI_TOKENS if token in variant), None)
    if expected is not None:
        if expected not in abis:
            raise BudgetError(
                f"variant {variant}: expected lib/{expected}/*.so, found {sorted(abis)}")
        # Split APK variants ship exactly one ABI; AAB variants may carry all.
        if "aab" not in variant and abis != {expected}:
            raise BudgetError(
                f"variant {variant}: split artifact must contain only {expected}, "
                f"found {sorted(abis)}")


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
        if probe.returncode == 0 and ("does not exist" in result.stderr
                or "exists on disk, but not in" in result.stderr):
            return None
        raise BudgetError(f"cannot read baseline at {ref}:{path}: {result.stderr.strip()}")
    return parse_baseline(result.stdout)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline-file", default=DEFAULT_BASELINE_FILE)
    parser.add_argument("--base-ref", default=None,
                        help="git ref holding the previous baseline (gate B)")
    parser.add_argument("--allow-baseline-increase", action="store_true",
                        help="maintainer flag from outside the repo (label/input)")
    parser.add_argument("--require", action="append", default=[],
                        metavar="VARIANT",
                        help="variant that must be present (repeatable)")
    parser.add_argument("--update", action="store_true",
                        help="write measured sizes as baseline (refused in CI)")
    parser.add_argument("--allow-partial-update", action="store_true",
                        help="--update may cover a subset of variants")
    parser.add_argument("--baseline-only", action="store_true",
                        help="only run gate B against --base-ref, no artifacts")
    parser.add_argument("artifacts", nargs="*",
                        help="variant=path pairs, e.g. rust-arm64-release=app.apk")
    args = parser.parse_args(argv)
    root = Path.cwd()
    try:
        if args.update and args.baseline_only:
            raise BudgetError("--update and --baseline-only are mutually exclusive")
        if args.base_ref and args.baseline_file != DEFAULT_BASELINE_FILE:
            raise BudgetError(
                f"--baseline-file is pinned to {DEFAULT_BASELINE_FILE} with --base-ref")
        baseline_path = root / args.baseline_file
        if not baseline_path.is_file():
            # Deleting the baseline after it existed at base is a gate
            # removal, not a bootstrap: fail unless maintainer flag.
            if args.base_ref:
                old = load_baseline_at_ref(args.base_ref, args.baseline_file, root)
                if old is not None:
                    if not args.allow_baseline_increase:
                        raise BudgetError(
                            "baseline file removed after existing at base ref "
                            "without --allow-baseline-increase")
                    if args.baseline_only:
                        print("baseline removal allowed by maintainer flag")
                        print("APK size baseline gate OK")
                        return 0
            raise BudgetError(f"baseline file missing: {args.baseline_file}")
        baseline = parse_baseline(baseline_path.read_text(encoding="utf-8"))
        if args.base_ref:
            old = load_baseline_at_ref(args.base_ref, args.baseline_file, root)
            if old is None:
                for line in check_bootstrap(baseline, args.allow_baseline_increase):
                    print(f"baseline increase: {line}")
                print("baseline bootstrap: no baseline at base ref")
            else:
                for line in check_baseline_not_raised(old, baseline, args.allow_baseline_increase):
                    print(f"baseline increase: {line}")
        if args.baseline_only:
            check_required(args.require, baseline["variants"], baseline)
            print("APK size baseline gate OK")
            return 0
        if not args.artifacts:
            raise BudgetError("no artifacts given (or pass --baseline-only)")
        sizes = {}
        paths = {}
        for spec in args.artifacts:
            if "=" not in spec:
                raise BudgetError(f"artifact must be variant=path, got {spec}")
            variant, path = spec.split("=", 1)
            if len(variant) > 64 or not VARIANT_NAME_RE.match(variant):
                raise BudgetError(f"invalid variant name: {variant!r}")
            if variant in sizes:
                raise BudgetError(f"duplicate artifact variant: {variant}")
            artifact = Path(path)
            if not artifact.is_file():
                raise BudgetError(f"variant {variant}: artifact missing: {path}")
            sizes[variant] = artifact.stat().st_size
            paths[variant] = artifact
        check_required(args.require, sizes, baseline)
        unknown = sorted(set(sizes) - set(baseline["variants"]))
        if unknown:
            raise BudgetError(f"unknown variant(s) not in baseline: {', '.join(unknown)}")
        if not args.update:
            for line in check_budget(sizes, baseline):
                print(line)
        if args.update:
            ci = [name for name in CI_ENV_VARS if name in os.environ]
            if ci:
                raise BudgetError(
                    f"--update refused in CI ({', '.join(ci)} present); "
                    "baseline changes need a reviewed PR")
            if set(sizes) != set(baseline["variants"]) and not args.allow_partial_update:
                missing = sorted(set(baseline["variants"]) - set(sizes))
                raise BudgetError(
                    "--update covers a subset of variants "
                    f"(missing: {', '.join(missing)}); pass --allow-partial-update")
            for variant, size in sorted(sizes.items()):
                validate_android_artifact(variant, paths[variant])
                if size > MAX_BASELINE_BYTES:
                    raise BudgetError(
                        f"variant {variant}: measured {size} exceeds cap {MAX_BASELINE_BYTES}")
                old_value = baseline["variants"][variant]["baseline_bytes"]
                if old_value is None and not args.allow_baseline_increase:
                    raise BudgetError(
                        f"variant {variant}: seeding null -> {size} requires "
                        "--allow-baseline-increase")
                if old_value is not None and size > old_value and not args.allow_baseline_increase:
                    raise BudgetError(
                        f"variant {variant}: overwrite raise {old_value} -> {size} "
                        "requires --allow-baseline-increase")
                if (old_value is not None and old_value - size > SHRINK_FLOOR
                        and not args.allow_baseline_increase):
                    # Same sudden-shrink fence as check mode: seeding a
                    # much smaller baseline hides a missing .so/asset.
                    raise BudgetError(
                        f"variant {variant}: overwrite shrink {old_value} -> "
                        f"{size} requires --allow-baseline-increase")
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
