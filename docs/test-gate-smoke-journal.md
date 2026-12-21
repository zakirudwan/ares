# Test gate, smoke tiers, and journal kill-process spec

Status: spec + first gates landed (l10n anti-drift, coverage measure
phase, PDF preview key, journal readback test, integration smoke
scaffold). Nothing here claims device acceptance: no emulator or phone
run has happened for these tiers yet.

## Smoke tiers

- **Tier 0 — static gates (CI, blocking).** `static-gates` job in
  `.github/workflows/pr-quality.yml`, parallel to the test shards:
  `flutter gen-l10n` must produce zero diff and zero porcelain entries
  under `lib/l10n`. Mutant-proven: a committed ARB string change turns
  the diff red; a committed deletion of a generated file turns the
  porcelain check red; a clean tree is green.
- **Tier 1 — unit/widget shards (CI, blocking).** Existing 8-shard
  `quality` job. Shards now also emit per-chunk lcov artifacts.
- **Tier 2 — coverage (CI, ratchet, blocking).** `coverage`
  job merges shard lcov via `scripts/check_coverage.py`, scope
  authored-lib-loaded (generated rust bridge, gen-l10n output,
  `*.g.dart`, `*.freezed.dart` excluded). The floor is **79.5%**
  (`floor_percent: 79.5`, `phase: ratchet` in
  `scripts/coverage_baseline.json`); PR-B dropped
  `continue-on-error` after green runs proved the floor, so the
  job now blocks. Gate B (`--base-baseline`) forbids lowering the
  floor or changing exclusions in the same PR that drops
  coverage. Gate A tolerance is 0.10 percentage points.
- **Tier 3 — integration smoke (scaffold only, not yet run).**
  `integration_test/smoke_test.dart` pumps `StartupApp` with bounded
  pumps and asserts the first frame renders without an exception. It
  has **not** been executed on an emulator or device (no KVM/Android
  SDK in the authoring VM); do not cite it as a passing smoke run
  until a device CI job exists.

## Journal kill-process test (spec, not implemented)

The turn journal's durability claim is about process death, so the
proof must kill a real process, in two phases:

1. **Phase A — force-stop.** Install the app, seed a binding + entry
   through the real UI/store path, `am force-stop`, relaunch, assert
   the journal restores exactly (binding identity, entry, last seq).
2. **Phase B — SIGKILL loop.** Repeat 20 iterations: start a write
   (upsert), `kill -9` the app process at a randomized point during
   the write, relaunch, assert the on-disk journal is either the
   complete previous value or the complete new value — never torn,
   never undecodable, never silently empty when a previous value
   existed. Any iteration producing a third state fails the gate.

Until this runs on a device/emulator, journal durability rests on the
unit-level readback/rollback tests only (including the mock
secure-storage channel test that corrupts the first read after a
write and asserts throw + rollback to the original value).

## Signing blocker

Release signing is fail-closed against the pinned upstream
certificate. Builds produced without that signer are unsigned for
upgrade purposes: CI can be green while the APK still cannot install
over an existing signed install. Choosing the production signer is a
user decision and remains a blocker for any install/upgrade smoke
claim; Tier 3 must not be reported as install-verified until the
signer decision lands and an install-over-existing test passes.

## Test-count delta vs upstream

Declared tests (same counting method both sides): fork **5020**,
upstream **6613**, delta **1593**. Decomposition of the delta:
`1601 + 106 - 114 = 1593` (arithmetic verified; independent
reproduction of the three components is still pending, so treat the
split as a working hypothesis, not audited fact). Rust `#[test]`
count is 626 upstream vs 0 in the fork, and neither side has
`integration_test` coverage upstream of this scaffold.
