# Hermes Prime — Nous sign-in return fix, adopsi leaf Ares v5.5.2 Batch A (spec)

Tanggal: 18 Des 2026. HEAD awal 79ec9db1 (branch
`rust-transcript-redaction`, CI hijau per audit). Acuan perilaku
upstream tag v5.5.2: `4373828e` fix(onboarding): refresh Nous
sign-in after browser return + `5665b088` feat(onboarding): adapt
first run and Nous sign-in for desktop (bagian launch mode saja;
first-run/l10n upstream TIDAK diambil — defer audit).
Audit: `~/workspace/graphify-lessons/helper-hermes-20261218-audit-v552.md`
("Adopt leaf: OAuth readback retry/reload (4373828e sebagian),
desktop launch mode (5665b088 sebagian)"). Lesson graphify
436/437 yang disebut brief tidak ditemukan di
`~/workspace/graphify-lessons/` maupun `docs/hermes-*.md` —
dicatat jujur, tidak dikarang.
Skill: dart-flutter-patterns (mounted guard sesudah await, fakes
over mocks, widget test) dibaca penuh.

## Batasan tetap

- Remote execution **Off**. Secure storage tetap Dart. Jurnal
  atomik **TERAKHIR**, tidak disentuh. Nol secret ditampilkan.
- 2 PNG dirty `docs/generation-speed-images/fixture-{dark,light}.png`
  milik kerjaan lain: tidak disentuh, tidak di-stage/commit.
- Keputusan state tetap di seam Rust yang ada (`rust_pos`,
  `rust_pob`), fail-loud `_PosPlanError`/`_PobPlanError`, tidak
  ada fallback Dart. `pobCatalogConfirmed` dijaga apa adanya.
- Nol l10n baru, nol metadata rilis 5.5.2 (reject audit).

## Masalah (sebelum batch)

1. `provider_oauth_screen.dart` `_openPhoneBrowser`: katalog
   hanya di-reload bila route browser pop `connected == true`
   (`posConnectedReload(connectedTrue:)`). Approval host-owned
   bisa durable walau readback route gagal / user keluar Back —
   baris "Signed out" basi tetap tampil.
2. `provider_browser_oauth_screen.dart` `_readback`: satu kali
   baca katalog; kegagalan transien saat kembali dari Custom
   Tab (runtime lokal resume/rotasi endpoint) langsung
   `verificationUnavailable`, tanpa retry, tanpa guard
   anti-tumpang-tindih, dan resume tidak membaca ulang walau
   sudah `_approved`.
3. `_openBrowser` selalu `LaunchMode.inAppBrowserView` —
   desktop runner tidak punya in-app browser view.

## Rencana

1. Rust `pos_connected_reload(returned) -> returned`: reload
   katalog setiap kembali dari route browser (Back/readback
   gagal termasuk), bukan hanya `connected == true`. Param
   diganti nama agar seam jujur; bridge diregenerasi
   (`flutter_rust_bridge_codegen`, pola `flutter_rust_bridge.yaml`).
2. Rust `provider_browser_oauth.rs` tambah keputusan murni:
   `pob_readback_entry(current, reading_back)`,
   `pob_readback_retry(attempt, confirmed)` (retry tepat 1x
   sesudah attempt pertama gagal),
   `pob_resume_readback(approved, reading_back)`,
   `pob_launch_mode_code(desktop)` (0 external, 1 in-app).
   Tes Rust untuk keempatnya + `pos_connected_reload`.
3. Dart browser screen adaptasi upstream ke seam fork:
   `_readingBack` guard (reset di `_start`, rotasi embedded, dan
   `_finish` — bump generation di sana mem-fence readback lama
   sehingga finally-nya tidak membersihkan flag generasi baru),
   `_confirmAccount` diekstrak (katalog -> `pobCatalogConfirmed`;
   error plan tetap rethrow fail-loud, error lain = belum
   terkonfirmasi), `_readback` loop maks 2 attempt dengan jeda
   750ms sebelum retry, `_resume` readback ulang bila approved,
   `providerOAuthBrowserLaunchMode()` memakai `isDesktopOs`
   yang ada (desktop external browser, mobile Custom Tab).
4. Tes `test/phone_browser_oauth_test.dart` pola upstream:
   `catalogFailures` di fake, readback transien retry ->
   Connected, keluar Back dari hasil belum terverifikasi tetap
   refresh status provider, launch mode desktop vs mobile.

## Sisa sesudah batch ini

Batch B dst v5.5.2 (NgField minLines) belum; first-run+SSH
installer tetap defer; signing gate/apksigner, smoke HP/
TalkBack, jurnal atomik terakhir, rilis bertag — per urutan
audit. Tes HP asli nol.

## Catatan integrasi-2 (18 Des 2026)

Dokumen di atas adalah spec batch c658 di atas 79ec9db1. Di branch
helper/hermes-integrate2-20261218, c658 di-merge (bukan cherry-pick)
ke atas integrasi 5 branch helper: latest-wins katalog p1
(`_catalogLoad`, termasuk jalur error + re-issue saat rotasi client)
dipertahankan, gate Rust c658 masuk sebagai `returned: true`, resume
sesudah Connected tidak membaca ulang, dan NgField minLines sudah
ada dari lane P1. Bukti compile/tes hijau wajib CI pr-quality
(VM OOM); tes HP asli tetap nol.
