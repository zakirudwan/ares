# Hermes Prime — Kanban board a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md dibaca utuh: WCAG
2.1/2.2 mobile — label/hint + reading order 1.3.1, color-only
1.4.1, contrast 1.4.3, resize 200% 1.4.4, reflow 1.4.10, touch
target >=48dp Android 2.5.5, pointer-gesture alternative 2.5.1,
name/role/value 4.1.2, status messages 4.1.3; decorative
di-hide, state diumumkan, grouping merge) +
flutter-dart-code-review penuh (Semantics/ExcludeSemantics/
MergeSemantics, semanticLabel, tappable >=48, teks ikut skala
sistem, const, no logic in build, l10n accessor,
mounted/context-after-await, widget test perilaku, analyze
bersih, no print/dynamic).
Graphify: 449 (konteks parent: 62a381d3 Bubbles pending +
seen-store + Agents/Discover a11y ter-push, CI hijau 4/4 per
head_sha; sisa final: wiring/a11y berikutnya paling berdampak,
jurnal atomik TERAKHIR, APK ramping/signing/tes HP).

## Kenapa Kanban

Permukaan UI terbesar yang belum kena audit a11y batch-batch
sebelumnya (Bots/Fleet/Discover/Local/Bubbles/@-picker/
sidebar/seen-store sudah): `kanban_board_screen.dart` 4.733
baris, 14 IconButton, drag-drop antar kolom, multi-select
bulk, detail sheet 4 tab. Move sudah punya alternatif menu
(2.5.1 sebagian terpenuhi), tapi state/label/target-nya bolong.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-only.
  Nol jalur eksekusi/kirim/move baru: drag, menu move, bulk,
  dispatch, orchestration, detail persis jalur lama. Semantics
  tap/long-press memanggil handler visual yang sama persis.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci lama cukup: `loading`, `close`,
  `clear_search`, `ng_board_title`, `ng_board_active`,
  `ng_board_boards`, `ng_board_card_actions`,
  `ng_board_open_details`, `ng_board_select_card`,
  `ng_board_move_menu`, `ng_board_assign_menu`,
  `ng_board_unlinked_parent`, label kolom/parked/blocked/
  goal-loop lama) — kunci baru wajib 14 locale.
- Nol Rust baru: tidak ada keputusan/gate baru; plan Rust KB1/
  KB2 dipakai apa adanya. Secure storage tetap Dart.

## Audit (sebelum batch)

Sudah ada: tooltip dispatch/orchestration/refresh/close-board/
add-to/collapse/pin/save-description/auto-describe/refresh-
task/refresh-log, menu kartu (open/select/move-to = alternatif
non-drag 2.5.1), chip filter/pinned/tab ber-selected bawaan,
ListTile switcher ber-selected, TabBar detail berlabel,
SwitchListTile orchestration berlabel.

Celah:
1. Spinner loading body + detail sheet tanpa semanticsLabel —
   busy tanpa nama (4.1.3), pola sama yang sudah diperbaiki di
   Bots/Fleet/Discover/Bubbles/sidebar.
2. Failure body + error detail: teks statis, bukan liveRegion
   (4.1.3); ikon error dekoratif ikut terbaca.
3. Judul board (InkWell switcher) tinggi ~28dp < 48dp (2.5.5),
   tanpa role button/hint; badge active-count node lepas dari
   judulnya (1.3.1).
4. Tombol clear search tanpa tooltip (4.1.2) — satu dari tiga
   IconButton tanpa tooltip; dua lainnya close detail sheet
   dan unlink parent (label target tidak terumumkan sama
   sekali, ikon link_off saja).
5. Header kolom bukan header semantics (1.3.1); tombol
   add/collapse `visualDensity: compact` ~32dp < 48dp (2.5.5);
   ikon lock hanya Tooltip (tidak terbaca screen reader,
   status locked hilang — 1.4.1/4.1.2).
6. Lane collapsed: InkWell tanpa button/expanded state,
   label teks terotasi; screen reader tidak tahu ini bisa
   dibuka (4.1.2).
7. Kartu tugas: id/prioritas/judul/chip node-node lepas
   (1.3.1), status kolom tidak ada di kartu sama sekali,
   selected hanya border warna 2dp (1.4.1/4.1.2), long-press
   select hanya sentuh (di wide touch-drag long-press dimiliki
   draggable — tidak ada aksi semantics setara, 2.5.1),
   Checkbox dipaksa SizedBox 24x24 < 48dp (2.5.5),
   PopupMenuButton kartu padding nol + ikon 18 = target
   ~18-40dp < 48dp (2.5.5). Kartu ghost (feedback/dimmed saat
   drag) ikut masuk semantics tree = duplikat.
8. Selection bar: PopupMenuButton bulk move/assign tanpa
   tooltip; label hanya teks Chip di dalamnya.

## Rencana batch

1. Loading/failure:
   - Kedua spinner `semanticsLabel: loading` (kunci lama).
   - Failure body: `Semantics(liveRegion: true)` membungkus
     teks error (+ hint plugin bila ada); ikon dekoratif
     `ExcludeSemantics`. Error detail sheet + teks load-failed
     detail: liveRegion yang sama.
2. Judul board: `Semantics(button, label: judul [+ active],
   hint: ng_board_boards, onTap: switcher)` +
   `ExcludeSemantics` visual + `ConstrainedBox(minHeight: 48)`.
   Failure (switcher mati): onTap null, button tetap dengan
   enabled false dari Semantics? — enabled hanya bila onTap
   ada; dicatat di tes bila terjangkau.
3. Clear search tooltip `clear_search`; close detail tooltip
   `close`; unlink parent tooltip
   `ng_board_unlinked_parent(pid)` (kunci lama, menyebut
   targetnya; tidak ada kunci aksi-unlink khusus dan kunci
   baru dilarang batch ini).
4. Header kolom: teks `Semantics(header: true)`; status
   locked masuk label header (label eksplisit header =
   "kolom · n" + locked bila drag-locked, ikon lock
   ExcludeSemantics); add/collapse constraints min 48x48
   (visual ikon tetap, baris header tumbuh — bukan clip,
   textScaler besar tetap aman).
5. Lane collapsed: `Semantics(button, expanded: false,
   label: "kolom (n)", onTap: expand)` + ExcludeSemantics
   visual; lebar 48 lama dipertahankan.
6. Kartu tugas (hanya kartu asli, `includeKeys`):
   - `Semantics(container, button, selected: selected bila
     mode seleksi aktif selain itu null, label eksplisit
     tersusun id, judul, kolom status, P-prioritas bila ada,
     assignee/parked, blocked-by bila ada, model override
     bila ada, goal-loop bila ada, onTap: handler tap lama,
     onLongPress: _selectCard)` — long-press semantics selalu
     ada (alternatif 2.5.1 walau touch-drag memiliki long-
     press sentuh; menu select lama tetap ada).
   - Teks/chip visual di-ExcludeSemantics supaya tidak dobel;
     Checkbox dan PopupMenuButton tetap node sendiri di dalam
     kartu (checked state + card-actions terpisah, urutan baca:
     kartu -> checkbox -> menu).
   - Checkbox: SizedBox 24 dibuang, target bawaan >=48
     dibuktikan rect semantics di tes.
   - PopupMenuButton kartu: padding 15 (18+30=48) dibuktikan
     rect; tooltip lama utuh.
   - Kartu ghost (feedback/dimmed): ExcludeSemantics penuh.
7. Selection bar: tooltip bulk move `ng_board_move_menu`,
   bulk assign `ng_board_assign_menu`.
8. Tes baru `test/kanban_a11y_test.dart` memakai fixture
   bersama `test/support/kanban_review_fixture.dart`:
   - Kartu satu node button berlabel berisi id+judul+kolom+
     assignee, tap action ada; long-press semantics memilih
     kartu (selection bar muncul).
   - Mode seleksi: kartu terpilih selected=true; checkbox dan
     menu kartu rect >=48.
   - Header kolom header=true; tombol add/collapse >=48;
     judul board button >=48 ber-hint boards.
   - Lane collapsed (collapse via tombol) button
     expanded=false, tap semantics membuka lagi.
   - Clear search ber-tooltip sesudah mengetik query.
   - Spinner/failure/detail-close/unlink: fixture tidak
     menyediakan jalur loading-lambat/failure/detail-parent
     tanpa fixture baru besar — dibuktikan analyze + pola
     identik batch sebelumnya (spinner berlabel, liveRegion,
     tooltip kunci lama), dicatat belum terbukti widget.
   - SemanticsHandle dispose eksplisit (pelajaran 443/444).
9. `flutter analyze` file terkait bersih; tes baru + regresi
   kanban_board/bots_kanban_layout terkait hijau lokal;
   self-review checklist kedua skill (reviewer independen
   tidak ada di depth 2/2 — kuota 15+15 tidak terpenuhi,
   jujur).
10. Push fork main + rust-transcript-redaction, ls-remote
    verifikasi sama persis (deploy key + ProxyCommand
    pelajaran 446). CI commit baru diverifikasi per head_sha
    API; API unauth rate-limit = retry berjarak, badge bukan
    bukti (155).

## Edge cases

- Kartu judul panjang ellipsis visual: label semantics judul
  utuh.
- textScaler 2-3x: header/judul/kartu tumbuh, minHeight/
  constraints bukan clip; layout test 2.0x lama jadi regresi.
- Selected di luar mode seleksi tidak mungkin (selectedIds
  kosong = mode mati di jalur lama); selected semantics hanya
  dikirim saat mode seleksi supaya kartu biasa tidak spam
  "not selected".
- Drag tetap jalan: Semantics onTap/onLongPress tidak
  mengambil gesture sentuh (InkWell + Draggable lama utuh);
  ghost exclude tidak mengubah feedback visual.
- Failure + judul board: switcher mati tetap mati.
- Bulk bar hanya muncul saat ada seleksi (jalur lama).

## Sisa final sesudah batch ini

Wiring/a11y permukaan berikutnya hanya bila audit menemukan
(kandidat belum diaudit: session_dock, settings/connect,
model sheet/wheel, cron, capability pages), jurnal atomik
TERAKHIR, APK ramping/signing/tes HP, secure storage tetap
Dart.
