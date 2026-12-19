# Red-test baseline — deps/httpgate batch, 2026-12-18

Five test files that were reported red during the dependency batch were run
at the pre-batch baseline and at the httpgate head, to separate pre-existing
failures from batch regressions.

## Method

- Head: `1f1d2d51e59291aefb6b0c0cd93377b80b7f5452`
  (branch `helper/hermes-httpgate-20261218`; gate commits `54a030eb`,
  `30574453`, `1f1d2d51` on top of `cb07dc44`).
- Baseline: `79ec9db1a1a932585f90e665e7ee8c2212d39902`, detached worktree
  created for this run and removed afterwards
  (`git worktree remove --force`; verified gone, head tree clean).
  The worktree path was `/tmp/hermes-red-baseline-79ec9db1/wt`; because the
  VM `/tmp` tmpfs (512 MiB) was 84% full with other agents' flutter tool
  dirs and the tracked tree is ~132 MB, `/tmp/hermes-red-baseline-79ec9db1`
  was a symlink to a gitignored directory under the head worktree's
  `build/`. Checkout content and git state are unaffected by the symlink.
- Toolchain: Flutter 3.44.0 stable (framework `559ffa3f75`), Dart 3.12.0,
  binary `~/workspace/flutter-sdk/flutter/bin/flutter`.
- Baseline: `flutter pub get --enforce-lockfile` exit 0
  (log sha256 `8b8b71435f3a7ae6d7659abe2341f40c84f99a363e999deacf06f745035fb83d`).
  Head: same command exit 0 before the runs.
- Each file run individually:
  `flutter test --no-pub -r expanded test/<file>.dart`
  (`TMPDIR` pointed at a gitignored `build/` dir in each worktree because
  the shared `/tmp` tmpfs filled during multi-file runs and killed test
  compilation with ENOSPC; this does not change test semantics).
- The subset is exactly these five files, no others:
  `isolated_preview_test`, `chat_received_recovery_projection_test`,
  `markdown_file_preview_limits_test`, `session_search_redirect_test`,
  `completion_channel_scope_test`. Counting method: each file was run
  once per condition and contributes its own flutter `+passed −failed`
  count; the totals below are the plain sum of the five per-file
  counts, so every test is counted exactly once per condition and no
  file appears in two rows. Numbers in this document are only ever
  that sum over this named subset, never a whole-suite count.
- Logs were kept in `/tmp/red-{head,baseline,baseline-headso}-<file>.log`
  on the VM; sha256 of each log is recorded below. Log hashes include
  timestamps/paths, so they identify the exact run, not a reproducible
  artifact. `/tmp` is not durable: the logs may already be gone when
  this is read, and nothing in the repository can re-verify them. The
  hashes only let a reader who still has a log confirm it is the one
  measured here; the conclusions below rest on the recorded counts
  and error text, not on re-readable logs.

## Results

| File | Baseline 79ec9db1, fresh worktree (no native lib) | Baseline + head debug cdylib (supplementary) | Head 1f1d2d51 |
|---|---|---|---|
| isolated_preview_test | exit 1, +3 −2 | exit 0, +5 | exit 0, +5 |
| chat_received_recovery_projection_test | exit 1, +0 −5 | exit 0, +5 | exit 0, +5 |
| markdown_file_preview_limits_test | exit 1, +0 −2 | exit 0, +2 | exit 0, +2 |
| session_search_redirect_test | exit 1, +0 −1 | exit 0, +1 | exit 0, +1 |
| completion_channel_scope_test | exit 1, +1 −3 | exit 0, +4 | exit 0, +4 |
| **Total** | **+4 −13** | **+17 −0** | **+17 −0** |

### Baseline failing test names (fresh worktree, no native lib)

- isolated_preview_test:
  - `replayed requests, wrong owner, vault and scripts cannot borrow page`
  - `console copy uses the selection, otherwise every retained line`
- chat_received_recovery_projection_test:
  - `retained unknown output cannot follow newer saved history`
  - `new live rows and same-public-id tools keep their exact ownership`
  - `ReceivedLifecycleOutcome.completed is never reclassified as uncertain output`
  - `ReceivedLifecycleOutcome.failed is never reclassified as uncertain output`
  - `no explicit route retention choice leaves source projection unchanged`
- markdown_file_preview_limits_test:
  - `padded table delimiter rows and long rules render in full`
  - `deeply nested markers still stop rich formatting`
- session_search_redirect_test:
  - `a 302 to another origin never delivers the deployment token or the custom headers, and search reports the redirect`
- completion_channel_scope_test:
  - `Android deletes the choice channels the current choice does not use; the historical channel stays`
  - `choosing a sound on android prunes channels and the hint states what it does not cover`
  - `choosing a sound on linux prunes channels and the hint states what it does not cover`

Every baseline failure above traces to the same root cause, but the
error text is not verbatim-identical across files, and this document
should not claim it is:

- isolated_preview, session_search and completion_channel logs carry
  the inner message in full:
  `Bad state: flutter_rust_bridge has not been initialized...`,
  wrapped per call site (`preview plan native failure`,
  `desktop_gateway plan native failure`, `_cpCode plan failed`,
  `_csndCode plan failed`).
- chat_received_recovery logs do **not** contain that inner message:
  the chat wrapper replaces it, showing only
  `Bad state: chat_display plan native failure: native failure`
  (and `chat_display keep plan ...`). The missing-native cause there
  is inferred from the wrapper, the stack frames in
  `chat_display_items.dart`, and the supplementary run below going
  green once a cdylib exists — not read verbatim from the log.
- markdown_file_preview logs show the message line-wrapped inside a
  widget error dump (`...flutter_rust_bridge has not been` /
  `initialized...` across lines, under `_McbPlanError`), so a plain
  text search for the full sentence misses it there.

`test/flutter_test_config.dart` loads `rust/target/{release,debug}/libares_rust.so`
when present and otherwise lets Rust-only tests fail loudly. A fresh
baseline worktree has no built cdylib; the head worktree has
`rust/target/debug/libares_rust.so` built 2026-12-18 13:14 UTC.

### Supplementary baseline run with native lib

To check whether the baseline code itself was red, the head debug cdylib
was hardlinked into the baseline worktree at
`rust/target/debug/libares_rust.so` and the five files were re-run.
All 17 tests passed (table above). Caveat: the native library is the head
build, not a baseline build, so this proves the baseline Dart/test code
passes against a compatible native core; it is not a byte-exact baseline
native build. The hardlink was removed with the baseline worktree.

Two checks strengthen that reading (verified with `git diff` between
baseline `79ec9db1` and head `1f1d2d51`):

- None of the five test files changed between baseline and head
  (`git diff --name-only 79ec9db1..1f1d2d51 -- <the five files>` is
  empty), so the baseline-red / head-green difference cannot be a
  test edit.
- The only Rust change in the range is
  `rust/src/api/ai_search_rewrite.rs` (+6 lines: 3xx maps to the
  degrade code in `ai_search_status_code`, plus its unit asserts).
  None of the five files exercises AI-search rewriting — their native
  plans are preview, chat_display, markdown_code_block,
  desktop_gateway and completion-channel — so the head cdylib
  differing from a baseline cdylib by that one change does not
  explain the supplementary run going green; the presence of any
  compatible cdylib does.

## Conclusion

- At head, all five files are green: 17/17, exit 0 each. No batch
  regression in these files.
- The baseline reds in a fresh worktree are an environment artifact
  (missing Rust cdylib), not pre-existing code failures, and the batch did
  not "fix" them. This run measured 2/5/2/1/3 (in the file order of
  the table above) without the native lib and 0 with it.
- Earlier notes reported 2/4/2/1/3 as pre-existing reds. Four of the
  five counts match this run exactly, which is consistent with those
  notes measuring the same missing-native effect. The chat count
  does not match (4 earlier vs 5 here), and nothing available proves
  the earlier 4 and this run's 5 are the same failures: the earlier
  run's log, worktree state and counting method are not recorded, and
  the chat wrapper hides the inner error text (see above), so even
  the cause of the earlier 4 cannot be read back. Treat the chat
  discrepancy as unexplained — possibly a different subset, a
  partial run, or one test not yet failing then — not as evidence
  for or against the missing-native explanation of this run's 5.
- Any future baseline comparison must build or supply the cdylib first,
  or the comparison measures the environment, not the code.

## Log sha256

Head (`/tmp/red-head-<file>.log`):

- isolated_preview_test: `c536607d39a1b57d45488cea964534955a10537e75e7efbbe1e9a211fff47f70`
- chat_received_recovery_projection_test: `2a2e5720ae08e748ad01409be946d52bb38796039ae84a691686ee47c1a5a5f0`
- markdown_file_preview_limits_test: `16682d29f8844ad5e55a21130aa6613d31fdc5515625f214ed572d76a7b3b541`
- session_search_redirect_test: `13c971e8bd752ad126f6eab06690ee16f4b3ca369d73d289efc5fc1933ac9516`
- completion_channel_scope_test: `df6d7288d642d4f08b54924c167932f144fba0aab50bc1ba6c8ec01dacaacc38`

Baseline, no native lib (`/tmp/red-baseline-<file>.log`):

- isolated_preview_test: `e7e0411a38b15a489005aae09bd9761a56a2ef4d2a884835a89cbc8319653f68`
- chat_received_recovery_projection_test: `616fef6b76c42dc57602ea4e2fa9fa335f0e1999674ce23cf893b323d8d5947d`
- markdown_file_preview_limits_test: `c60d89a0aa744b07500c655fc51740a57e82ccce435bf40697f3b6d83d3e33b9`
- session_search_redirect_test: `fa514c90b1fc6f3d5514ba7b2bff23be3ca56a2bc0c6055b210402e661ea0c4e`
- completion_channel_scope_test: `3ab418ae6cd5ebfce7eb0e682872fac5cacd25b4a932503f86e61b8d1932ecd0`

Baseline + head debug cdylib (`/tmp/red-baseline-headso-<file>.log`,
session file is `red-baseline-headso-session.log`):

- isolated_preview_test: `ae12598cd93814172f2e0a056cf7e3b78a114d4666eca0cbdad533880bebdb7d`
- chat_received_recovery_projection_test: `c82eecc888c1865cffb04ea431b7421830317a1cc5e6b54d9219f7ea5a5c0cc8`
- markdown_file_preview_limits_test: `80fed63ba6ff3c3fd1843efafc9f66434757eb7447803f405ce1742ef7afaad5`
- session_search_redirect_test: `35010444da9d11ce3aa84de0f24d26e57f01e7235870bf93d134c0247f75e887`
- completion_channel_scope_test: `79878fb44dfe11c98fe133856b10c774bff1d9793fe4ed80940c3b16d4c15920`
