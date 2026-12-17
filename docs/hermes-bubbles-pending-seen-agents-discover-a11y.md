# Hermes Prime — Bubbles pending + seen-store + Agents/Discover sisa + a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md dibaca utuh: WCAG
2.1/2.2 mobile — label/hint + reading order 1.3.1, color-only
1.4.1, contrast 1.4.3, resize 200% 1.4.4, reflow 1.4.10, touch
target >=48dp Android 2.5.5, name/role/value 4.1.2, status
messages 4.1.3; decorative di-hide, state diumumkan, grouping
merge) + flutter-dart-code-review penuh (Semantics/
ExcludeSemantics/MergeSemantics, semanticLabel, tappable >=48,
teks ikut skala sistem, const, no logic in build, l10n accessor,
mounted/context-after-await, widget test perilaku, analyze
bersih, no print/dynamic).
Graphify: 448 dibaca (a2dbfea3 Bubbles/@-picker a11y ter-push
fork main+rust-transcript-redaction ls-remote sama; CI a2dbfea3
FINAL hijau 4/4 per head_sha; sisa final persis batch ini:
pending-bubble label, seen-store seam, Agents/Discover sisa,
jurnal atomik TERAKHIR, APK ramping/signing/tes HP).

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-only.
  Nol jalur eksekusi/kirim baru, mention insert-only utuh,
  [SILENT] display-only utuh, kartu persetujuan tidak disentuh,
  seen-store tidak mengubah keputusan unread/markRead/markUnread
  (gate Rust seen_chats + fallback Dart dipakai apa adanya).
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`) tidak
  disentuh, tidak di-stage.
- Nol l10n baru (kunci lama cukup: `task_status_pending`
  "Pending", `loading`, `ng_running`, label attention lama
  `ng_unread_finished`/`ng_unread_updates`/
  `ng_hermes_is_waiting_for_you`, `chat_actions`) — kunci baru
  wajib 14 locale.
- Nol Rust baru: tidak ada keputusan/gate baru. Secure storage
  tetap Dart.

## Audit (sebelum batch)

### Bubbles pending (`chat_view.dart` `_UserBubble`)

Sudah ada (a2dbfea3): copy semantics long-press + hint
ter-merge, notice error liveRegion, status Working liveRegion,
loading-older berlabel.
Celah: `item.pending` hanya alpha teks 0.6 dan footer waktu
disembunyikan — opacity adalah satu-satunya penanda (1.4.1),
screen reader tidak mendengar status apa pun (4.1.2/4.1.3).
Kunci lama `task_status_pending` ("Pending", 14 locale) sudah
ada dan dipakai label status lain — tidak perlu kunci asing.

### Seen-store seam (`sessions_sidebar.dart` `_tile`)

Sudah ada: `NgSeenStore.isUnread` -> attention
waiting/finished/updates, dot 8dp ber-`Semantics(label:)`,
judul bold + tint, menu ⋯ ber-tooltip `chat_actions`,
filter ChoiceChip ber-selected bawaan, tile destinasi
Agents/Fleet/Local berlabel button >=48 (40dc6c87).
Celah:
1. Dot label adalah node lepas sesudah judul/waktu: reading
   order memisahkan status unread dari chat-nya (1.3.1);
   judul, detail, snippet, waktu, dot belum satu node.
2. Chat terpilih (selected) hanya warna surface + weight:
   tidak ada `selected` di semantics (4.1.2, color-only 1.4.1).
3. Spinner chat aktif (`s.isActive`) tanpa semanticsLabel dan
   ikon waiting tanpa label: aktif-tapi-sudah-dibaca tidak
   terumumkan sama sekali; waiting terumumkan hanya lewat dot
   lepas (4.1.3/4.1.2).
4. Tinggi tile satu-baris: padding vertikal 10+10 + satu baris
   label ~20 = ~40dp < 48dp (2.5.5) bila detail/snippet mati.
5. Tombol ⋯ dipaksa 28x28 shrinkWrap < 48dp (2.5.5).
6. Spinner load-more sidebar (`listPlan & 16`) tanpa
   semanticsLabel — busy tanpa nama (4.1.3), pola sama yang
   sudah diperbaiki di Bots/Fleet/Discover/Bubbles.
7. Long-press tile (menu aksi) hanya sentuh: tidak ada aksi
   semantics long-press setara (2.5.1), walau ⋯ desktop ada.

### Agents/Discover sisa

- Bots (`bots_screen.dart`): semua IconButton ber-tooltip,
  semua spinner berlabel (audit grep batch ini), header seksi
  header+button+count >=48 (7038e893). Sisa: `SegmentedButton`
  tab Roster/Rooms/... tinggi bawaan Material ~40dp < 48dp
  (2.5.5); label/tooltip segmen sudah benar.
- Discover (`workspace_discovery_view.dart`): busy berlabel,
  failure liveRegion, header seksi, 2 IconButton ber-tooltip
  (7038e893). Sisa: ListTile repo + ListTile hidden tanpa
  `minTileHeight` eksplisit — baris hidden satu-baris bisa
  <48dp (2.5.5); repo dua-baris aman tapi tidak dijamin.
- Fleet: tidak ada celah baru di audit batch ini; regresi dijaga.

## Rencana batch

1. `chat_view.dart` `_UserBubble`:
   - Pending: caption visual `task_status_pending` di bawah
     bubble (pola caption steered, posisi footer yang memang
     disembunyikan saat pending) + `value:` semantics pada node
     bubble ter-merge yang sama, supaya status terbaca menyatu
     dengan teks + hint copy. Alpha 0.6 tetap sebagai penanda
     visual kedua, bukan satu-satunya.
   - Bukan pending: tidak ada caption/value baru (nol spam).
     Failure tetap jalur lama (`ng_not_sent` + retry).
2. `sessions_sidebar.dart` `_tile` + load-more:
   - `Semantics(button, selected, label: eksplisit, onTap,
     onLongPress: menu aksi)` + `ExcludeSemantics` visual
     (pola header Bots 7038e893): label tersusun judul, detail,
     snippet, waktu, lalu status seen-store jadi satu node
     button; tap tetap buka chat, long-press semantics membuka
     menu yang sama dengan long-press sentuh. Tombol ⋯ tetap
     node terpisah di luar Semantics ini. (MergeSemantics
     dicoba dulu dan terbukti tes membuang flag button/selected
     di tile ini — label eksplisit yang dipakai.)
   - Ikon waiting/spinner aktif dekoratif di dalam exclude;
     statusnya masuk label eksplisit: attention label bila
     marked, selain itu waiting -> `ng_hermes_is_waiting_for_you`
     (termasuk chat terbuka yang attention-nya dipaksa none),
     aktif -> `ng_running` (aktif + sudah dibaca tetap
     terumumkan, tidak dobel saat unread).
   - `ConstrainedBox(minHeight: 48)` di dalam InkWell tile
     (boleh tumbuh saat textScaler besar, bukan clip).
   - Tombol ⋯: visual 28dp tetap (overlay di atas waktu yang
     disembunyikan, judul tidak bergerak — invarian tes lama),
     `shrinkWrap` dibuang supaya padded tap target bawaan
     Material mencapai >=48dp, dibuktikan rect semantics.
   - Spinner load-more `semanticsLabel: ngL.loading`.
3. Agents/Discover:
   - Bots `SegmentedButton.styleFrom(minimumSize: Size(0, 48))`
     — segmen >=48dp, label/tooltip/selected bawaan utuh.
   - Discover kedua ListTile `minTileHeight: 48`.
4. Tes:
   - Perluas `test/bubbles_mention_picker_a11y_test.dart`:
     bubble pending ber-caption "Pending" terlihat + node
     semantics value "Pending" menyatu hint copy; bubble biasa
     tanpa value/caption Pending.
   - Tes baru `test/seen_sidebar_agents_discover_a11y_test.dart`
     (harness sidebar dari nextgen_unread_test + bots fixture):
     tile unread satu node label berisi judul + "Finished,
     unread reply", button + tap action, tinggi >=48; tile
     terpilih selected=true; tile aktif-sudah-dibaca label
     berisi "Running"; long-press semantics membuka menu aksi;
     ⋯ >=48 saat tampil (hover desktop) atau dicatat jujur bila
     harness tidak menjangkau; tab Bots segmen >=48.
     Discover ListTile butuh gateway fixture discovery; bila
     tidak terjangkau, dibuktikan analyze + pola minTileHeight
     identik picker a2dbfea3 yang sudah ter-tes, dicatat belum
     terbukti widget.
   - SemanticsHandle dispose eksplisit (pelajaran 443/444).
5. `flutter analyze` file terkait bersih; tes baru + regresi
   bubbles/unread/bots_fleet/chat_row_menu terkait hijau lokal;
   self-review checklist kedua skill (reviewer independen tidak
   ada di depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
6. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis (deploy key + ProxyCommand pelajaran
   446). CI commit baru diverifikasi per head_sha API; API
   unauth rate-limit = retry berjarak, badge bukan bukti (155).

## Edge cases

- Pending + failure bersamaan: caption Pending + baris
  not-sent/retry lama; tidak ada jalur kirim ulang baru.
- Pending teks kosong (lampiran saja): caption tetap tampil,
  value semantics hanya pada node bubble teks; dicatat.
- Tile selected + waiting: attention dipaksa none untuk chat
  di layar (perilaku lama), selected tetap terumumkan.
- Judul panjang ellipsis visual: label semantics judul utuh
  (MergeSemantics memakai teks penuh, bukan hasil ellipsis).
- textScaler 2-3x: tile/tab/ListTile tumbuh, minHeight bukan
  clip; label utuh.
- MergeSemantics tidak menghapus widget: find.text/key tes
  lama aman; tap visual tetap InkWell yang sama.
- Seen-store: nol perubahan data/keputusan; markRead dari
  menu tetap jalur lama.

## Sisa final sesudah batch ini

Agents/Discover/Bubbles wiring lebih dalam hanya bila audit
berikutnya menemukan, jurnal atomik TERAKHIR, APK
ramping/signing/tes HP, secure storage tetap Dart.
