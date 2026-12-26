#!/usr/bin/env python3
"""Measure-only APK/AAB size report (integrate42).

Never writes the baseline and never fails on size/variance: exit
non-zero only for invalid input (missing file, not a ZIP, unknown
variant, missing --signing). Unsigned reports are labelled
comparable_to_baseline=false because baselines are signed variants.
Host RSS is a labelled runner build proxy, never device RSS.
"""
import argparse
import hashlib
import json
import os
import sys
import zipfile
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts.check_apk_size_budget import BudgetError  # noqa: E402


def validate_report_artifact(variant: str, apk: Path) -> list:
    """Measure-only validation: real APK/AAB shape, expected ABI present.

    Unlike the budget gate's baseline-seeding validation, extra ABIs
    are reported, not rejected: the unsigned Rust lane builds with
    --target-platform android-arm64 but plugin AARs still package
    armeabi-v7a/x86_64 jniLibs, so the artifact is not split-only.
    """
    try:
        with zipfile.ZipFile(apk) as archive:
            names = archive.namelist()
    except (zipfile.BadZipFile, OSError) as error:
        raise BudgetError(
            f"variant {variant}: artifact is not a ZIP/APK/AAB: {error}") from error
    if "aab" in variant:
        if "base/manifest/AndroidManifest.xml" not in names:
            raise BudgetError(
                f"variant {variant}: AAB must carry "
                "base/manifest/AndroidManifest.xml")
    elif "AndroidManifest.xml" not in names:
        raise BudgetError(
            f"variant {variant}: APK must carry root AndroidManifest.xml")
    abis = sorted({name.split("/")[2 if name.startswith("base/") else 1]
                   for name in names
                   if (name.startswith("lib/") or name.startswith("base/lib/"))
                   and name.endswith(".so") and name.count("/") >= 2})
    if not abis:
        raise BudgetError(f"variant {variant}: no lib/<abi>/*.so in artifact")
    if "arm64" in variant and "arm64-v8a" not in abis:
        raise BudgetError(
            f"variant {variant}: expected lib/arm64-v8a/*.so, found {abis}")
    return abis


def category(name: str) -> str:
    n = name[5:] if name.startswith("base/") else name
    if n.startswith("lib/"):
        parts = n.split("/")
        return f"lib/{parts[1]}/" if len(parts) > 2 else "lib/"
    if n.startswith("classes") and n.endswith(".dex"):
        return "classes*.dex"
    for prefix in ("assets/", "res/", "META-INF/", "kotlin/"):
        if n.startswith(prefix):
            return prefix
    if n in ("resources.arsc", "AndroidManifest.xml"):
        return n
    return "other"


def build_report(variant, signing, apk: Path, baseline_path: Path,
                 host_rss_kb=None, host_rss_label=None, top=50):
    baseline = json.loads(baseline_path.read_text())
    variants = baseline.get("variants", {})
    if variant not in variants:
        raise BudgetError(f"unknown variant: {variant}")
    if not apk.is_file():
        raise BudgetError(f"artifact missing: {apk}")
    abis = validate_report_artifact(variant, apk)
    total = apk.stat().st_size
    cats = {}
    entries = []
    names = []
    with zipfile.ZipFile(apk) as archive:
        for info in archive.infolist():
            names.append(info.filename)
            cat = category(info.filename)
            row = cats.setdefault(cat, {"category": cat, "entries": 0,
                                        "compressed_bytes": 0,
                                        "uncompressed_bytes": 0})
            row["entries"] += 1
            row["compressed_bytes"] += info.compress_size
            row["uncompressed_bytes"] += info.file_size
            entries.append({"name": info.filename,
                            "compressed_bytes": info.compress_size,
                            "uncompressed_bytes": info.file_size})
    for row in cats.values():
        row["pct_of_total"] = round(100.0 * row["compressed_bytes"] / total, 4) if total else 0.0
    entries.sort(key=lambda e: (-e["compressed_bytes"], e["name"]))
    compressed_sum = sum(e["compressed_bytes"] for e in entries)
    base = variants[variant].get("baseline_bytes")
    delta = total - base if isinstance(base, int) else None
    variance = round(100.0 * delta / base, 4) if delta is not None and base else None
    duplicates = sorted(n for n, c in Counter(names).items() if c > 1)
    return {
        "schema": 1,
        "variant": variant,
        "signing": signing,
        "abis": abis,
        "comparable_to_baseline": signing == "signed",
        "sha256": hashlib.sha256(apk.read_bytes()).hexdigest(),
        "total_bytes": total,
        "baseline_bytes": base,
        "delta_bytes": delta,
        "variance_pct": variance,
        "tolerance_bytes": variants[variant].get("tolerance_bytes"),
        "categories": [cats[k] for k in sorted(cats)],
        "top_entries": entries[:top],
        "duplicate_entries": duplicates,
        "zip_overhead_bytes": total - compressed_sum,
        "zip_overhead_note": "headers/central-directory/zipalign/APK Signing Block v2",
        "host_rss": ({"kb": host_rss_kb, "label": host_rss_label,
                      "kind": "host-proxy",
                      "note": "peak RSS build di runner CI, BUKAN RSS aplikasi di HP"}
                     if host_rss_kb is not None else None),
        "commit": os.environ.get("GITHUB_SHA"),
    }


def render_md(r):
    lines = [f"## APK size report — {r['variant']} ({r['signing']})", "",
             f"- total: {r['total_bytes']} bytes",
             f"- baseline: {r['baseline_bytes']} (measure phase)" if r["baseline_bytes"] is None
             else f"- baseline: {r['baseline_bytes']} delta {r['delta_bytes']} ({r['variance_pct']}%)",
             f"- comparable_to_baseline: {str(r['comparable_to_baseline']).lower()}",
             f"- zip_overhead_bytes: {r['zip_overhead_bytes']} ({r['zip_overhead_note']})"]
    if r["host_rss"]:
        lines.append(f"- host_rss_kb: {r['host_rss']['kb']} — {r['host_rss']['note']}")
    lines += ["", "| category | entries | compressed | uncompressed | % |",
              "|---|---:|---:|---:|---:|"]
    for c in r["categories"]:
        lines.append(f"| {c['category']} | {c['entries']} | {c['compressed_bytes']} | "
                     f"{c['uncompressed_bytes']} | {c['pct_of_total']} |")
    lines += ["", "Top entries:", ""]
    for e in r["top_entries"]:
        safe = e["name"].replace("|", "\\|").replace("`", "'")
        lines.append(f"- `{safe}` {e['compressed_bytes']} bytes")
    return "\n".join(lines) + "\n"


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--variant", required=True)
    p.add_argument("--signing", required=True, choices=("unsigned", "signed"))
    p.add_argument("--apk", required=True, type=Path)
    p.add_argument("--out-json", required=True, type=Path)
    p.add_argument("--out-md", required=True, type=Path)
    p.add_argument("--baseline", type=Path, default=Path("tool/apk_size_baseline.json"))
    p.add_argument("--host-rss-kb", type=int)
    p.add_argument("--host-rss-label")
    p.add_argument("--top", type=int, default=50)
    a = p.parse_args(argv)
    try:
        report = build_report(a.variant, a.signing, a.apk, a.baseline,
                              a.host_rss_kb, a.host_rss_label, a.top)
    except (BudgetError, OSError, ValueError, zipfile.BadZipFile) as error:
        print(f"apk_size_report: {error}", file=sys.stderr)
        return 2
    a.out_json.parent.mkdir(parents=True, exist_ok=True)
    a.out_md.parent.mkdir(parents=True, exist_ok=True)
    a.out_json.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    a.out_md.write_text(render_md(report))
    print(f"{report['variant']} {report['signing']} total={report['total_bytes']} "
          f"baseline={report['baseline_bytes']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
