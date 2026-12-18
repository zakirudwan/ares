# Hermes Prime — video / document / PDF preview controls a11y (spec)

Tanggal: 18 Des 2026. HEAD awal 9e22a1a7 (CI hijau 10/10;
3ce34cf9 12/12). Sisa eksplisit
`hermes-diagnostics-audio-preview-a11y.md`: "Video/document/PDF
preview controls (seek video pola label sama seperti audio lama,
PDF page nav label tooltip saja)".
WCAG 2.2: 1.1.1 non-text content (label gambar PDF), 1.3.1
info/relationships (label konteks selectable), 2.5.8/2.5.5 target
>=48dp, 4.1.2 name/role/value (button/slider adjustable/selected/
disabled), 4.1.3 status messages (failed/empty liveRegion; posisi
video BUKAN live — berubah tiap detik).

Skill: accessibility-audit (nama+role tiap kontrol, target size,
status diumumkan, gambar berlabel; snapshot semantics bukan
screen reader — tidak diklaim) + flutter-dart-code-review §7
(Semantics/ExcludeSemantics/MergeSemantics, semanticLabel gambar,
target >=48, state tidak hanya warna) §6 widget test, §13 l10n
kunci lama, §15 analyze bersih. Graphify lesson 451: pola batch
lalu — Semantics container label konteks, SelectableText tidak
di-Exclude, slider satu node adjustable, position non-live,
filename di label gabungan, handler lama persis.

## Batasan tetap

- Semantics/display-only. Handler lama persis: play/pause, mute,
  seek (session.seekTo), speed (_setSpeed), PDF render prev/next.
  Semantics onTap/onIncrease/onDecrease memanggil jalur yang sama.
- Remote execution tetap **Off**. Jurnal atomik **TERAKHIR**,
  tidak disentuh. Tanpa squash. 2 PNG dirty
  `docs/generation-speed-images/fixture-{dark,light}.png`
  tidak disentuh, tidak di-stage.
- Nol l10n baru — kunci ada semua: `attachment_video_play/pause`,
  `attachment_video_mute/unmute`, `attachment_video_seek`,
  `attachment_video_speed`, `attachment_video_failed`,
  `attachment_document_failed`, `attachment_document_empty`,
  `attachment_previous_page`, `attachment_next_page`,
  `attachment_pdf_page` + filename data itu sendiri.
- Nol Rust baru: plan avp/adp/apd dipakai apa adanya, input sama;
  komposisi label/value = presentasi Dart. Enabled/disabled dari
  plan lama (avpSliderEnabled, apdPdfPrev/NextEnabled).
- Plumbing filename opsional (`String? filename`, default null =
  label generik lama): dialog meneruskan `controller.ref.filename`
  ke video/document/PDF; caller/test lama tanpa filename utuh.

## Audit (sebelum batch)

1. Video (`attachment_video_preview.dart`): play/mute IconButton
   tooltip saja (label semantics kosong/generik), constraints tema;
   seek `Semantics(label)` node label terpisah dari thumb adjustable
   tanpa label (pola audio lama sebelum 3ce34cf9), value persen
   default; speed `Semantics(label)` membungkus Wrap chip — chip
   label `1×` tanpa konteks speed/filename, target chip <48dp;
   position text polos tanpa label konteks; failed text polos
   tidak diumumkan; tidak ada filename sama sekali di widget.
2. Document (`attachment_document_preview.dart`): failed/empty
   text polos tidak diumumkan; SelectableText node value tanpa
   label konteks (tidak jelas dokumen mana); tidak ada filename.
3. PDF (`attachment_preview_dialog.dart` `_AttachmentPdfPreview`):
   prev/next IconButton tooltip saja, disabled tidak eksplisit di
   semantics, constraints tema; page text polos; page image
   `Image.memory` tanpa semanticLabel; tidak ada filename.

## Rencana implementasi

1. Video: `filename` opsional. Play/mute:
   `Semantics(container, button, enabled: true, label:
   '<Play|Pause|Mute|Unmute> · <filename>', onTap handler sama)`
   + Exclude IconButton constraints min 48x48 (tooltip visual
   tetap). Seek: node adjustable tunggal pola audio —
   `Semantics(container, slider, enabled: avpSliderEnabled,
   label: 'Video position · <filename>', value:
   '<posisi> / <durasi> · <persen>%', increased/decreasedValue
   langkah 10%, onIncrease/onDecrease)` + Exclude Slider visual;
   visual + semantics lewat satu `_seekFraction` (session.seekTo
   yang sama, clamp 0..1, fence polos session hilang). Di batas
   0%/100% aksi+nilai langkah null. Speed chip per chip:
   `Semantics(container, button, enabled: true, selected:
   avpSpeedSelected, label: 'Playback speed · <n>× · <filename>',
   onTap _setSpeed sama)` + Exclude ChoiceChip dalam
   ConstrainedBox min 48x48 (selected visual tetap). Wrapper
   Semantics label speed lama dihapus (konteks pindah ke chip).
   Position: `Semantics(container, label: 'Video position ·
   <posisi> / <durasi> · <filename>')` + Exclude teks, **tanpa
   liveRegion**. Failed: `Semantics(container, liveRegion, label:
   '<failed> · <filename>')` + Exclude teks.
2. Document: `filename` opsional. Failed/empty:
   `Semantics(container, liveRegion, label: '<teks> ·
   <filename>')` + Exclude teks. Selectable:
   `Semantics(container, label: filename, child: SelectableText)`
   **tanpa Exclude** (seleksi/copy utuh, pola diagnostics 451);
   filename null = SelectableText polos lama persis. Notice/
   truncated tidak diubah.
3. PDF: `_AttachmentPdfPreview(filename:)` dari dialog. Prev/next:
   `Semantics(container, button, enabled: apdPdfPrev/NextEnabled,
   label: '<Previous|Next page> · <filename>', onTap render sama
   / null saat disabled)` + Exclude IconButton constraints 48,
   onPressed lama persis (null = disabled visual). Page text:
   `Semantics(container, label: '<Page n of m> · <filename>')` +
   Exclude teks. Page image `semanticLabel: '<filename> ·
   <Page n of m>'` (filename null = page text saja); errorBuilder
   teks info tetap (bukan Exclude, pesan error tidak tertelan).
4. CI gap: `scripts/push_relay_live_gate.py --self-test` belum
   jalan di CI (script + doc masuk 3ce34cf9/9e22a1a7 tanpa wiring)
   — tambah ke step python yang ada di `pr-quality.yml`
   (shard mana pun, python3 sudah ada sebelum Flutter setup).
5. Tes baru `test/video_document_pdf_preview_a11y_test.dart`
   (pola diagnostics_audio_preview_a11y): video play/mute bernama
   filename >=48 semantics tap = handler lama (play->pause label
   berganti, mute volume 0), seek satu node label+value,
   increase 10% -> seek 1 detik dari 10, decrease balik, position
   label non-live, speed chip label+selected >=48 semantics tap
   ganti selected, failed liveRegion; document selectable label
   filename + value teks utuh, failed + empty liveRegion; PDF
   lewat dialog: prev disabled eksplisit halaman 1, next bernama
   >=48 semantics tap -> halaman 2 (prev enabled, next disabled),
   page text label, image semanticLabel filename+page.
   SemanticsHandle dispose eksplisit.

## Edge cases

- Filename null (caller lama): label generik kunci l10n saja,
  perilaku lama; filename panjang: label gabungan utuh, visual
  ellipsis tetap di header dialog.
- Seek durasi 0/belum siap: slider disabled (plan lama), value
  posisi saja, tanpa aksi increase/decrease — tidak mengarang
  durasi. Increase di 100% / decrease di 0%: null.
- Position label berubah tiap detik, hanya terbaca saat difokus;
  tidak ada liveRegion per detik (anti spam, lesson 451).
- PDF render gagal di tengah: nav enabled mengikuti plan lama
  (loading/page), label tidak berubah; image errorBuilder teks
  tetap tampil.
- Document loader gagal/empty sesudah loading: liveRegion
  mengumumkan sekali saat label muncul/berubah.

## Sisa sesudah batch ini

Label prompt/message sangat panjang, permukaan lain belum
diaudit, gate live push relay lawan gateway asli (blocker HP +
plugin server, `hermes-push-relay-live-gate.md`), jurnal atomik
TERAKHIR, APK ramping/signing/tes HP asli, screen reader asli
belum diuji (snapshot semantics saja).

## Hasil implementasi (18 Des 2026)

Diimplementasikan persis rencana 1-5: 3 file lib
(`attachment_video_preview.dart`, `attachment_document_preview.dart`,
`attachment_preview_dialog.dart`) + tes baru 4 tes + spec ini +
wiring `--self-test` push gate di `pr-quality.yml` (step python
yang ada). Semantics-only, handler lama persis, remote execution
Off, jurnal atomik tidak disentuh, nol l10n baru, nol Rust baru,
2 PNG dirty tidak disentuh/tidak di-stage. Catatan:
`video_player` hanya menerapkan speed ke platform saat playing —
tes membuktikan selected berganti saat semantics tap dan speed
1.5 sampai ke platform sesudah Play.

Bukti lokal (flutter SDK VM 3.44.0):
- Tes baru 4/4: video play/mute bernama 48dp + seek adjustable
  increase/decrease 10% + speed chip selected 48dp + position
  bukan live, video failed live, document selectable label+value
  + failed/empty live, PDF prev disabled eksplisit/next bernama
  48dp semantics tap halaman 2 + page label + image label.
- Regresi terkait: video/document/preview/routes/diagnostics
  76 lolos 1 gagal flaky (diagnostics preview image, decode
  timing di bawah beban paralel); rerun file itu sendiri 4/4.
- `flutter analyze --no-pub --fatal-infos` penuh: No issues found.
- `scripts/push_relay_live_gate.py --self-test`: pass (8 kasus).

Reviewer independen tidak ada di depth 2/2 — kuota 15+15 tidak
terpenuhi, jujur.
