# Lean APK + voice + Android Auto: measured facts and live-test spec

Basis 79ec9db1 vs Ares v5.5.2 (tag b9a99f6e). No phone/DHU test has run;
nothing here claims live behavior.

## Size facts (measured from config/manifests, not from a built APK)

- No APK/AAB/.so/dex exists in the worktree, so per-component APK sizes are
  unmeasured. The only in-repo number ("artifact 76 MB") was a stale note,
  not a baseline; it has been removed from release notes.
- Sherpa-ONNX wake-word AAR download: 49,441,341 B for 4 ABIs; KWS model
  in every APK: 5,253,530 B, stored uncompressed (`noCompress onnx`).
  Split-per-ABI already ships one ABI per APK; the model is the floor.
- Flutter assets packaged: ~1,837,105 B (providers 418,867; brand marks
  405,618; 6 font files 804,892; licence/docs 207,728). Simulated PNG
  trim (provider logos 256->128, brand 1024->512) saves ~463 KB
  uncompressed; not yet applied, needs visual check.
- Fork lockfile 203 packages at basis (198 after this batch) vs upstream 209; fork already dropped the
  WebView stack. Unused deps removed in this batch: cupertino_icons
  (font 257,628 B, verify in FontManifest of a real build) and
  flutter_riverpod (lock -5 packages). go_router removal lives on the
  deps branch; material_ui/cupertino_ui leave only after that merges.
- Dead Dart: 63 files unreachable from main (55 test-referenced, 8
  orphans). AOT already excludes them; deleting saves ~0 APK bytes.
- Budget gate: scripts/check_apk_size_budget.py, baseline+5 MiB per
  variant in tool/apk_size_baseline.json. Today every baseline is null
  (measure phase: reports only, never fails on size) and only the Rust
  arm64 lane calls it; upstream split/AAB variants are not gated yet.
  Gate B runs on PRs against the base SHA: raising/clearing baseline or
  tolerance, removing a variant, or adding a measured variant fails
  without an explicit out-of-repo flag. Sudden shrink >5 MiB also fails
  once a baseline exists. Filling measured baselines is the open step.

## Voice facts

- Pause/resume read-aloud does not exist (interface prepare/speak/stop);
  native pseudo-pause is dormant and unsafe to wire naively (chunk
  mismatch). Adding pause is a product decision with per-path semantics.
- Fixed here: public Stop cancels a queued claim; barge-in monitor error
  no longer clears reading state; stop plan failure falls back to direct
  engine stop.
- Known open: audio-focus loss ignored by TTS plugin, no becoming-noisy
  receiver, barge-in monitor dies after 60 s listen window, client-direct
  synthesize timeout/redirect gating lives on the httpgate branch.

## Android Auto facts

- Notification-only messaging; no CarAppService/media session in fork or
  upstream. Play variant strips Auto declarations; parked AAOS is a
  separate standalone build.
- Missing vs v5.5.2: projection detection + user toggle bundle
  (CarProjection.kt, android_auto_notifications.dart, settings card,
  manifest provider, 5 tests) and voice_error_detail.dart leaf. Adopt as
  one leaf batch with Semantics added; decide the Play `<queries>`
  provider explicitly. Streaming STT/TTS cluster stays deferred
  (token-in-URL, desktop_local_runtime dependency, no live contract).

## Live spec (run before any voice/Auto/lean claim)

Entry criteria: targeted unit/widget suites green in CI, exact build
variant + signing channel recorded, device matrix filled (Android
version, OEM, Android Auto/DHU version, USB/WiFi + unknown-sources,
test account/server), evidence captured per case (screen recording,
logcat, waveform where latency is claimed). A case passes only when its
expected result below holds in 3/3 repetitions; any privacy leak
(audio to speaker after headset unplug, approval/secret in a car
notification) is a blocker, not a note. Cases marked BLOCKED wait for
the named adoption and must not be reported as tested.

1. Build release split-per-ABI, record exact bytes per APK into the
   baseline file via a reviewed PR; verify FontManifest has no
   CupertinoIcons; check sherpa .so present once per ABI. Pass: every
   variant baseline non-null, budget gate fails on +5 MiB mutant.
2. Phone: read-aloud long reply, Stop during switch, barge-in at
   5/30/70 s, incoming call, navigation prompt, headset unplug,
   background/lock, mic permission revoked. Pass: Stop silences TTS
   within 500 ms (waveform), barge-in at 5/30 s stops TTS within 1 s;
   70 s is a known-defect probe (monitor dies at 60 s) — record only,
   blocker if claimed fixed. Headset unplug must not route TTS to
   speaker. Audio-focus loss is a known defect: record, blocker if
   claimed fixed.
3. TalkBack: voice composer elapsed not re-announced per second, mute
   toggled state spoken, wake tap + long-press actions reachable,
   Start/Stop hands-free and Stop response labels in traversal order,
   live-region Ready/error spoken, focus restored after permission
   dialog, large font scaling without clipped controls, TalkBack
   speech vs read-aloud TTS conflict recorded.
4. DHU + physical phone (non-Play build), parked/passenger only: Auto
   notification, voice reply into same session, mark-read, projection
   connect/disconnect mid-turn, process-death reply expiry + queue
   drain on next start, notification permission/channel denied, OEM
   background restriction, 30-min token expiry/replacement, concurrent
   turn from phone/other client, account edit/delete revokes token,
   reconnect after uncertain delivery, body-tap opens correct session,
   plain-alert fallback when car path fails, Play variant negative test
   (Auto declarations stripped). Toggle off/on: BLOCKED until the
   projection/toggle bundle is adopted.
5. Install/upgrade: split APK matching phone ABI installs, upgrade
   keeps data/session, wrong-ABI rejected, cross-channel
   (GitHub/Play/F-Droid/Rust) signature mismatch and versionCode
   downgrade behavior documented for the user before release.
