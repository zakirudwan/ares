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
- Flutter assets packaged at basis: ~1,837,105 B (providers 418,867;
  brand marks 405,618; 6 font files 804,892; licence/docs 207,728).
  PNG trim plan A applied: brand marks 1024->512 and provider logos
  256->128 (premultiplied resize, fireworks + icon.png untouched),
  measured saving 483,468 B across 21 files (820,547 -> 337,079 B).
  Visual check on device still open.
- Fork lockfile 203 packages at basis (198 after this batch) vs upstream 209; fork already dropped the
  WebView stack. Unused deps removed in this batch: cupertino_icons
  (font 257,628 B, verify in FontManifest of a real build) and
  flutter_riverpod (lock -5 packages). json_annotation demoted from
  direct to transitive (0 references; still in lock via
  json_serializable dev). go_router removal lives on the deps branch
  (untouched here); build_runner untouched; material_ui/cupertino_ui
  leave only after that merges.
- Dead Dart: 63 files unreachable from main (55 test-referenced, 8
  orphans). AOT already excludes them; deleting saves ~0 APK bytes.
- Budget gate: scripts/check_apk_size_budget.py, baseline+5 MiB per
  variant in tool/apk_size_baseline.json, wired into every lane
  (upstream 3 split APKs + Play AAB signed-only before upload,
  Automotive AAB, Rust arm64; SHA256SUMS beside each upload).
  **Measure-only, not active**: today every baseline is still null, so
  the gate reports sizes and never fails on size; it only becomes a
  size gate after measured baselines land in a reviewed PR. No fake
  numbers were seeded. Gate B runs on PRs against the base SHA using
  the script as it exists at the base ref (push: pre-push SHA):
  seeding null->measured, raising/clearing baseline or tolerance,
  removing a variant or the baseline file, or a measured bootstrap
  fails without the maintainer `allow-baseline-increase` label flag.
  Parser caps baseline <=512 MiB and tolerance <=5 MiB; --update
  validates ZIP/AndroidManifest/lib-ABI, refuses any CI env, needs
  --allow-partial-update for subsets and the maintainer flag for
  seeding/overwrite-raise. CODEOWNERS covers gate files (effective
  only if branch protection requires code-owner review).

## Voice facts

- Pause/resume read-aloud restored from upstream v5.5.2 for the
  provider-direct speaker only (PausableDirectVoiceAudioSink); relay and
  device-engine reads keep Stop alone, as upstream. Native pseudo-pause
  remains dormant and unsafe to wire naively (chunk mismatch).
- Fixed earlier: public Stop cancels a queued claim; barge-in monitor
  error no longer clears reading state; stop plan failure falls back
  to direct engine stop.
- Barge-in restart (Dart-only deviation from the Rust-plan pattern:
  session/epoch/onDead logic lives in Dart, no new Rust plan): listen
  sessions re-arm after the 60 s window/session end while the read is
  current, fenced by epoch+session; error sessions restart bounded
  (3) then onDead fires once and the indicator clears while playback
  continues. Explicit stop/interrupt never fires onDead.
- Audio-focus loss now stops TTS in the pinned flutter_tts patch:
  LOSS/TRANSIENT/CAN_DUCK listener captures exact owner+epoch, so a
  stale loss cannot stop a replacement utterance. Manifest SHA regen.
- Becoming-noisy: EventChannel receiver (registered only while Dart
  subscribes during a read) stops NgReadAloud on headset unplug
  instead of rerouting to speaker. Scope is read-aloud only;
  hands-free/live/settings-preview playback is not covered.
- Still open: client-direct synthesize timeout/redirect gating lives
  on the httpgate branch; no live device evidence for any of the
  above yet.

## Android Auto facts

- Notification-only messaging; no CarAppService/media session in fork or
  upstream. Play variant strips Auto declarations; parked AAOS is a
  separate standalone build.
- Android Auto remains deferred for Play: the Play variant strips
  Auto declarations and no CarAppService is claimed. Missing vs
  v5.5.2: projection detection + user toggle bundle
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
   70 s must still interrupt (session restart) — blocker if the
   monitor is dead after the 60 s window. Headset unplug must stop
   read-aloud, not route TTS to speaker. Audio-focus loss (call /
   navigation) must stop TTS; a stale loss must not stop the next
   utterance.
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

## Gate Play — keputusan tercatat, belum diputuskan (19 Des 2026)

Integrasi leaf2+lean membawa `isPlayBuild` (`ARES_PLAY_BUILD=true` di CI rilis
Play): bundle Play kehilangan kategori screen Phone use dan gate notifikasi
Android Auto berubah. Ini BUKAN dormant di rilis Play. Keputusan sadar pemilik
wajib sebelum merge ke main / rilis Play: terima strip Play apa adanya
(kebijakan distribusi upstream), atau ubah gate. Sampai keputusan itu ada,
branch integrasi tidak di-merge ke main.

Catatan integrasi 19 Des 2026: bundel Android Auto Dart dormant sudah
teradopsi leaf2 (notifikasi + settings card + tes), tetapi wiring produksi,
CarProjection.kt, dan `<queries>` provider belum ada — toggle live tetap
BLOCKED. PhoneAccessibilityService dihapus dari bundle Play persis upstream v5.5.2
(overlay Play + verifier menolak semua accessibility service di Play);
GitHub/sideload tetap memilikinya. Keputusan pemilik yang tersisa: strip
kategori screen phone-use di Play dan `<queries>` provider Android Auto.
