# Hermes Prime — diagnostics / audio position / preview dialog a11y (spec)

Tanggal: 18 Des 2026. HEAD awal 9a27f62c, CI hijau 4/4.
Lanjutan sisa final `hermes-media-failure-queue-a11y.md`:
diagnostics selectable label, audio position, preview dialog
penuh. WCAG: 1.1.1 label gambar, 1.3.1 header/grouping,
2.5.5 target >=48dp, 4.1.2 name/role/value (slider
adjustable), 4.1.3 status (feedback liveRegion).

## Batasan tetap

- Semantics/display-only. Handler lama persis: toggle details,
  copy clipboard, play/pause, seek, close pop, retry
  ensureBytes, save/share. Semantics onTap/onIncrease/
  onDecrease memanggil jalur handler yang sama.
- Remote execution tetap **Off**. Jurnal atomik **TERAKHIR**,
  tidak disentuh. Tanpa squash. 2 PNG dirty
  `docs/generation-speed-images/fixture-{dark,light}.png`
  tidak disentuh, tidak di-stage.
- Nol l10n baru. Kunci lama: `composer_failure_details`,
  `rel_ops_cap_mcp_log`, `attachment_audio_seek`,
  `attachment_close`, `attachment_retry` + message/filename
  data itu sendiri sebagai konteks label gabungan.
- Nol Rust baru: plan frc/aap/apd dipakai apa adanya.
  Komposisi label/value semantics = presentasi Dart.

## Audit (sebelum batch)

1. Diagnostics: `SelectableText(diagnosticsText)` node value
   tanpa label konteks — tidak jelas diagnostics milik
   kegagalan mana. Copy sudah bernama
   `Copy diagnostics · message`. MCP log
   (`capability_pages.dart` `mcp-log-text`) pola sama:
   SelectableText tanpa label.
2. Audio: slider `Semantics(label: seek)` node label terpisah
   dari node thumb adjustable (probe: thumb value `50%` tanpa
   label, node label tanpa aksi); value persen default saja,
   tanpa posisi/durasi. Position text polos tanpa label
   konteks. Play/pause sudah bernama (batch lalu), failed
   sudah liveRegion.
3. Preview dialog: filename teks polos bukan header; close
   IconButton label kosong (tooltip saja), generik, ukuran
   tema; feedback teks polos tidak diumumkan; retry
   TextButton.icon label teks generik tanpa filename,
   minimumSize tidak eksplisit; image preview tanpa
   semanticLabel; text/document selectable sudah benar.

Probe semantics sebelum coding (tes sementara, dihapus):
`Semantics(container, label)` membungkus SelectableText
menghasilkan satu node label konteks + value teks + aksi
seleksi tetap — jadi SelectableText TIDAK boleh di-Exclude.
Slider polos di dalam Semantics label menghasilkan dua node
(label tanpa aksi, thumb tanpa label); pola model-wheel
`Semantics(slider, label, value, increased/decreasedValue,
onIncrease/onDecrease)` + ExcludeSemantics visual memberi
satu node adjustable bernama.

## Rencana + hasil implementasi

1. Diagnostics (`failure_recovery_card.dart`):
   `Semantics(container, label: 'Details · <message>',
   child: SelectableText)` — selectable/copy semantics utuh,
   copy button tidak diubah. MCP log sama:
   label `MCP log` (kunci `rel_ops_cap_mcp_log`; log server
   maupun file log sama-sama MCP, nama server tidak disimpan
   di state `_logs` jadi tidak dikarang).
2. Audio (`attachment_audio_preview.dart`): slider jadi node
   adjustable tunggal `Semantics(container, slider, enabled:
   seekEnabled, label: attachment_audio_seek, value:
   '<posisi> / <durasi> · <persen>%', increased/decreasedValue
   langkah 10%, onIncrease/onDecrease)` + ExcludeSemantics
   Slider visual (sentuh/drag tidak berubah). Seek visual +
   semantics lewat satu `_seekFraction` (session.seek yang
   sama, fence polos bila session/durasi hilang). Plan Rust
   aapSeekEnabled/aapSeekValueActive dievaluasi sekali per
   build, input sama persis. Belum ada durasi: value posisi
   saja (`0:00`), disabled, tanpa aksi increase — tidak
   mengarang durasi. Position text:
   `Semantics(container, label: 'Audio position · <posisi> /
   <durasi>')` + Exclude teks, **tanpa liveRegion** (berubah
   tiap detik = spam pengumuman). Play/pause tetap.
3. Preview dialog (`attachment_preview_dialog.dart`):
   filename `Semantics(container, header, label: filename)`
   + Exclude teks; close `Semantics(container, button,
   label: 'Close preview · <filename>', onTap pop sama)` +
   Exclude IconButton constraints min 48x48 (tooltip visual
   tetap); feedback `Semantics(container, liveRegion,
   label: feedback)` + Exclude teks; retry
   `Semantics(container, button, label: 'Retry ·
   <filename>', onTap ensureBytes sama)` + Exclude
   TextButton.icon minimumSize 48; image preview
   `attachmentImage(..., semanticLabel: filename)` (parameter
   opsional baru, caller thumbnail lama null = perilaku lama
   persis). Text SelectableText + document preview tidak
   diubah.
4. Tes baru `test/diagnostics_audio_preview_a11y_test.dart`
   (pola media_failure_queue): diagnostics label+value
   selectable + copy bernama; audio slider disabled sebelum
   load, sesudah play value `0:00 / 0:10 · 0%`,
   increasedValue, semantics increase -> seek 1 detik ->
   value/position label `0:01` bukan liveRegion; preview
   image retry bernama >=48 -> semantics tap memuat bytes,
   header + image dua node filename (header vs isImage),
   feedback `File saved` liveRegion, close bernama >=48
   semantics tap pop; preview text header + SelectableText
   utuh + close semantics tap. Node image baru muncul
   sesudah decode selesai — tes menunggu runAsync, bukan
   mengarang node. SemanticsHandle dispose eksplisit.

## Edge cases

- Label gabungan memuat message/filename utuh; visual
  ellipsis tetap (pola batch sebelumnya).
- Audio increase di 100% / decrease di 0%: aksi + nilai
  langkah null, bukan seek keluar rentang. Fraksi di-clamp
  0..1 seperti slider visual lama.
- Position label berubah tiap detik tapi hanya terbaca saat
  difokus; slider value sama. Tidak ada liveRegion per detik.
- Image decode gagal: errorBuilder teks info tetap tampil
  (semantics teks itu sendiri); label filename tidak
  menelan pesan error karena bukan ExcludeSemantics.
- Feedback liveRegion: label hanya berubah saat feedback
  berubah (saved/failed/dll), bukan per rebuild.

## Sisa sesudah batch ini

Video/document/PDF preview controls (seek video pola label
sama seperti audio lama, PDF page nav label tooltip saja),
label prompt/message sangat panjang, permukaan lain belum
diaudit, gate live push relay (lihat
`hermes-push-relay-live-gate.md`), jurnal atomik TERAKHIR,
APK ramping/signing/tes HP asli.

## Hasil implementasi (18 Des 2026, belum commit/push)

Diimplementasikan persis rencana 1-4: 4 file lib
(`failure_recovery_card.dart`, `capability_pages.dart`,
`attachment_audio_preview.dart`,
`attachment_preview_dialog.dart`) + tes baru 4 tes + spec
ini + `hermes-push-relay-live-gate.md` +
`scripts/push_relay_live_gate.py`. Semantics-only, handler
lama persis, remote execution Off, jurnal atomik tidak
disentuh, nol l10n baru, nol Rust baru, 2 PNG dirty tidak
disentuh/tidak di-stage.

Bukti lokal (flutter SDK VM):
- Tes baru 4/4: diagnostics label+value selectable, audio
  slider disabled->value/increase seek 1 detik/position
  bukan live, preview image retry/header/image/feedback
  live/close pop, preview text selectable utuh.
- Regresi terkait 75/75 total termasuk tes baru:
  media_failure_queue_a11y, attachment_preview,
  attachment_preview_routes, attachment_audio_preview,
  audio_preview_presence, failure_card_switch_note;
  capability_navigation + model_cron_capability_a11y 4/4.
- `flutter analyze --fatal-infos` penuh: No issues found.
- `scripts/push_relay_live_gate.py --self-test`: 3 kasus
  stub lolos, VAPID tidak bocor. Gate live relay asli
  belum jalan (blocker HP + plugin server, lihat doc gate).

Reviewer independen tidak ada di depth 2/2 — kuota 15+15
tidak terpenuhi, jujur. Commit/push/CI: menunggu parent.
