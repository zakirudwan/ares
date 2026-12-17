# Hermes Prime — Local Hermes screen a11y + shared NextGen a11y seam

Spec ditulis sebelum coding (batch 18 Des 2026, lanjutan 40dc6c87).
Graphify 443 dibaca: sidebar/palette/deeplink Agents/Fleet/Local selesai,
seam berikutnya paling berdampak = layar tujuan itu sendiri. Audit:
BotsScreen 18 Semantics/tooltip di 14/14 IconButton, FleetScreen 3/3
IconButton ber-tooltip, NgLocalRuntimeScreen 0 Semantics sama sekali
(944 baris) — layar Local adalah lubang a11y terbesar yang tersisa.

## Masalah (WCAG 2.1/2.2, skill accessibility-testing)
- Status runtime (running/starting/stopping/stopped) + pill: teks biasa,
  perubahan status tidak diumumkan (4.1.3 status messages), ikon memory
  dekoratif tidak di-exclude (1.1.1), pill terpisah dari status.
- Kartu error (`ng-local-error-text`): muncul diam-diam, screen reader
  tidak tahu ada kegagalan download/start/load (4.1.3).
- Progress download: LinearProgressIndicator tanpa semanticsLabel/value
  eksplisit; persen hanya teks visual terpisah (4.1.2 name/role/value).
- Loading awal: CircularProgressIndicator tanpa label (4.1.2).
- Kartu unsupported: judul bukan header (1.3.1).
- Device requirements: cukup/tidak cukup hanya warna ikon
  (c.text2 vs c.warning) — color-only (1.4.1); baris tidak tergabung.
- `_kv` label/nilai terbaca sebagai dua node lepas (1.3.1).
- Dropdown model: labelText hardcoded Inggris "On-device model",
  tidak terlokalisasi (3.1.2 / konsistensi l10n).
- Shared widgets (dipakai layar Local + seluruh NextGen):
  - `NgSectionLabel` (39 pemakaian): bukan header semantics (1.3.1),
    teks di-uppercase visual ikut terbaca apa adanya.
  - `NgPill` tappable (connect_screen): InkWell tanpa role button,
    tinggi ~24dp < 48dp (2.5.5), ikon dekoratif tidak di-exclude.
    Pill non-tappable: ikon dekoratif juga tidak di-exclude.
  - `NgPrimaryButton` busy: label hilang diganti spinner tanpa label —
    tombol jadi tanpa nama saat sibuk (4.1.2); ikon dekoratif.

## Scope batch ini
1. `lib/nextgen/ui/local_runtime_screen.dart` (navigation/behavior nol
   berubah; tidak ada jalur download/start/stop/bind baru, remote
   execution tetap Off, tidak menyentuh kartu persetujuan):
   - Status row: `Semantics(liveRegion: true, label: '<status>. <pill>')`
     + ExcludeSemantics isi visual, key `ng-local-status-semantics`.
   - Error card: `Semantics(liveRegion: true, label: visibleError)` +
     ExcludeSemantics teks visual (key teks dipertahankan untuk tes lama).
   - Progress: `semanticsLabel` = teks status yang sama dengan teks
     visual, `semanticsValue` = persen saat determinate.
   - Loading: `CircularProgressIndicator(semanticsLabel: ng_local_title)`.
   - Unsupported title: `Semantics(header: true, label: ...)` +
     ExcludeSemantics visual.
   - Requirements row: MergeSemantics + ikon status bentuk-beda
     (check_circle_outline cukup / warning_amber_rounded tidak cukup)
     di samping ikon kategori, ikon dekoratif di-exclude.
   - `_kv`: MergeSemantics.
   - Dropdown labelText: `ngL.ng_local_model_section` (key lama, nol
     l10n baru — pelajaran CI l10n 17 Des: key baru wajib 14 locale).
   - Ikon dekoratif (memory, fact_check) ExcludeSemantics.
2. `lib/nextgen/ui/widgets.dart`:
   - `NgSectionLabel`: Semantics(header: true, label: text asli) +
     ExcludeSemantics teks uppercase; trailing tetap di luar semantics.
   - `NgPill`: ikon/leading dekoratif ExcludeSemantics; bila onTap:
     Semantics(button: true, label: text) + ExcludeSemantics teks +
     ConstrainedBox(minHeight: 48). Non-tappable: tampilan sama persis.
   - `NgPrimaryButton`: spinner busy `semanticsLabel: label`; ikon
     dekoratif ExcludeSemantics. Perilaku press/busy (Rust flag) utuh.
3. Nol Rust baru (tidak ada keputusan baru; semua flag lama dipakai),
   nol l10n baru, tanpa squash, 2 PNG dirty lama tidak disentuh,
   jurnal atomik tetap TERAKHIR (tidak disentuh batch ini).

## Edge cases
- liveRegion status: rebuild ListenableBuilder tiap notify controller —
  label sama tidak mengumumkan ulang (platform hanya umumkan perubahan).
- Pill tappable minHeight 48: layout connect_screen tumbuh vertikal;
  tes connect yang mengukur posisi bisa terpengaruh — jalankan tes terkait.
- NgSectionLabel header: find.text tetap menemukan teks visual
  (ExcludeSemantics tidak menghapus widget), tes lama aman.
- Text scale besar: MergeSemantics tidak mengubah layout; pill minHeight
  boleh tumbuh.
- Error kosong: kartu tidak dirender (perilaku lama), tidak ada liveRegion
  kosong yang mengumumkan apa pun.

## Tes
- Baru `test/nextgen_local_a11y_test.dart` (widget): NgSectionLabel
  header+label asli, NgPill tappable button+label+>=48dp dan non-tappable
  bukan button, NgPrimaryButton busy tetap berlabel, layar Local
  (platform double pola local_full_runtime_ui_test): status liveRegion,
  error liveRegion, section header, _kv tergabung. SemanticsHandle
  dispose eksplisit (pelajaran 443).
- Regresi: local_full_runtime_ui, local_runtime_model_picker,
  nextgen_agents_fleet_local_routing, clarify_option_wrap.
- `flutter analyze` file terkait; CI GitHub bukti akhir (CI 40dc6c87
  dipantau; API unauth rate-limit saat spec ditulis, retry berkala).

## Fix CI 40dc6c87 (ditemukan saat batch ini)
CI 40dc6c87: Native success, Build APK in_progress, PR Quality FAILURE
shard 2+6. Shard 6 chunk 15 = nextgen_machine_sources: baris tile ketiga
sidebar (40dc) mendorong hasil search keluar viewport 800x600 sehingga
'Row local' tidak terbangun — ter-reproduksi lokal di 40dc bersih.
Fix produk, bukan tes: saat query search aktif, tile navigasi disembunyikan
(search fokus ke hasil; tile kembali saat query dikosongkan). Keputusan
tetap Rust: bit7 baru di `ss2_list_plan` (tiles shown = query kosong),
Dart max 127->255, tes Rust bit7. Shard 2 chunk 14 =
nextgen_chat_row_menu: rect fixture tercatat (66fb445, dua baris tile)
geser +72dp persis tinggi baris tile ketiga; _kAndroidRects diperbarui
+72 dengan catatan asal. Routing+insights di chunk sama hijau lokal.

## Di luar scope
Jurnal atomik (TERAKHIR), APK ramping/signing/tes HP, secure storage
(tetap Dart), wiring Agents/Discover lebih dalam (Bots/Fleet sudah
ber-tooltip; audit mendalam batch berikutnya), slash /fleet|/local.
