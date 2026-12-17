# Hermes Prime — Bubbles/@-picker seam berikutnya + a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md + README: WCAG 2.1/2.2
mobile — label/hint + reading order 1.3.1, color-only 1.4.1,
contrast 1.4.3, resize 200% 1.4.4, reflow 1.4.10, touch target
>=48dp Android 2.5.5, name/role/value 4.1.2, status messages
4.1.3; decorative di-hide, state diumumkan, grouping) +
flutter-dart-code-review penuh (Semantics/ExcludeSemantics/
MergeSemantics, semanticLabel, tappable >=48, teks ikut skala
sistem, const, no logic in build, l10n accessor, mounted/
context-after-await, widget test perilaku, analyze bersih).
Graphify: 447 dibaca (CI 44bcb1ac hijau 4/4 per head_sha; commit
7038e893 section-header/dynamic-type/Discover-loading ter-push
fork main+rust-transcript-redaction ls-remote sama; CI 7038e893
bacaan terakhir 3 success + Build APK rust-transcript-redaction
50148259512 in_progress, lalu API unauth rate-limit — batch ini
verifikasi final 7038e893 4/4 per head_sha lagi, badge bukan
bukti pelajaran 155).

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-only.
  @-picker tetap insert-only (tidak ada jalur kirim/eksekusi baru,
  mention tidak mengontak agent), Bubbles [SILENT] tetap
  display-only (data `chat.items` tidak dibuang), kartu
  persetujuan tidak disentuh.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`) tidak
  disentuh, tidak di-stage.
- Nol l10n baru (kunci lama cukup: `agent`, `loading`,
  `composer_reference_remove`, `copy_message`, `ng_working`/
  `ng_working_2`) — kunci baru wajib 14 locale.
- Nol Rust baru: tidak ada keputusan/gate baru; gate Rust lama
  composer_reference_assist/chat_view dipakai apa adanya.
  Secure storage tetap Dart.

## Audit (sebelum batch)

### @-picker / composer assist (`composer_reference_assist.dart`, 637 baris)

Sudah ada: mention insert-only `filterMentionNames` (prefix,
duplikat ambigu dibuang, `:`/`/` milik reference), baris
reference ber-meta lokal (file/folder/url/...), chip reference
InputChip onPressed (menu copy/remove) + onDeleted, baris
ListTile onTap (role button bawaan).
Celah:
1. Baris mention `meta: ''` dan `kind: 'mention'` tidak pernah
   sampai ke semantics: screen reader hanya mendengar "@nama"
   tanpa tahu ini agent (beda dari reference @file: yang ber-meta)
   — name/role tidak lengkap (4.1.2/1.3.1).
2. Baris saran `ListTile(dense: true)` tanpa `minTileHeight`
   eksplisit: tinggi target tidak dijamin >=48dp (2.5.5),
   apalagi baris satu-baris tanpa subtitle (mention/emoji).
3. Chip reference: tombol hapus memakai tooltip generik bawaan
   Material ("Delete"), bukan "Remove reference" yang sudah ada
   kuncinya — aksi hapus tidak menyebut sasarannya (4.1.2).
   Tinggi chip visual ~32dp; apakah tap target padded mencapai
   48dp belum pernah dibuktikan tes.
4. Dynamic type: baris/chip belum dibuktikan tidak overflow di
   textScaler 2.0 viewport sempit (1.4.4/1.4.10).

### Bubbles/status (`chat_view.dart` seam [SILENT] + baris chat)

Sudah ada (120abb3c): [SILENT] disembunyikan display-only,
tidak dibaca auto-read/live-voice/seed, tombol read-aloud manual
disembunyikan untuk token persis; IconButton ber-tooltip;
header/liveRegion clarify (6097+).
Celah seam berikutnya:
1. `_statusLine` (chat running): spinner tanpa semanticsLabel
   dan teks "Working · frame" bukan live region — status tidak
   diumumkan screen reader (4.1.3); spinner dekoratif duplikat
   teks di sebelahnya harus di-exclude, bukan node lepas.
2. Spinner loading-older (`ng-loading-older`): tanpa
   semanticsLabel — busy tanpa nama (4.1.3/4.1.2), pola sama
   yang sudah diperbaiki di Bots/Fleet/Discover.
3. Notice error (`NgNoticeItem.error`): teks merah saja, bukan
   live region — error yang muncul tidak diumumkan (4.1.3),
   warna tidak boleh jadi satu-satunya penanda (1.4.1).
4. Bubble user: copy hanya lewat `GestureDetector.onLongPress`
   — tidak ada aksi semantics long-press/hint, jadi pengguna
   screen reader tidak punya jalur copy yang setara (2.5.1
   single-pointer alternative / 4.1.2). Pending hanya alpha 0.6
   (opacity sole indicator) — dicatat; label pending butuh
   kunci status yang tepat, tidak dipaksakan dari kunci asing
   batch ini bila semantics value tidak terbukti bersih.

## Rencana batch

1. `composer_reference_assist.dart`:
   - `_rows` menerima label semantics opsional per baris; baris
     mention berlabel `'@<nama>, <agent>'` (kunci lama `agent`),
     visual tidak berubah. Baris reference/emoji/argument tetap
     label title(+subtitle) bawaan ListTile.
   - `ListTile(minTileHeight: 48)` semua baris saran (boleh
     tumbuh saat textScaler besar, bukan clip).
   - InputChip `deleteButtonTooltipMessage:
     l10n.composer_reference_remove`.
2. `chat_view.dart`:
   - `_statusLine`: `Semantics(liveRegion: true, label: teks
     working, child: ExcludeSemantics(Row spinner+teks))` —
     satu node status, spinner tidak duplikat.
   - Loading-older: `CircularProgressIndicator(semanticsLabel:
     ngL.loading)`.
   - Notice error: bungkus `Semantics(liveRegion: true, ...)`
     hanya saat `item.error`; notice biasa tidak live (hindari
     spam riwayat).
   - Bubble user: `Semantics(onLongPress: copy, hint:
     ngL.copy_message)` di sekitar bubble, jalur copy sama
     persis (clipboard + toast), tanpa mengubah visual/aksi
     sentuh lama.
3. Tes widget baru `test/bubbles_mention_picker_a11y_test.dart`:
   - Picker: controller "@" + mentionNames -> baris mention
     berlabel semantics "@nama, Agent", role button, tinggi
     >=48; tap baris menyisipkan "@nama " insert-only (teks
     composer berubah, tidak ada kirim); baris reference tetap
     ber-meta.
   - Chip: teks "@diff" -> chip tampil, tooltip hapus
     "Remove reference", tap target semantics >=48 (atau catat
     jujur bila padded tidak mencapai dan perbaiki).
   - Dynamic type: picker textScaler 2.0 viewport 400dp tidak
     overflow, baris tetap >=48.
   - Bubbles: harness silent yang ada diperluas/di-reuse —
     status running liveRegion berlabel Working; notice error
     liveRegion; bubble user node long-press + hint copy dan
     aksi semantics-nya menyalin teks (clipboard mock).
     Loading-older butuh hasOlder fixture; bila harness tidak
     menjangkau, dibuktikan analyze + pola identik spinner
     berlabel yang sudah ter-tes, dicatat belum terbukti widget.
   - SemanticsHandle dispose eksplisit (pelajaran 443/444).
4. `flutter analyze` file terkait bersih; tes baru + regresi
   silent-wiring/leaf-mention terkait hijau lokal; self-review
   checklist kedua skill (reviewer independen tidak ada di
   depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
5. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis (deploy key + ProxyCommand pelajaran
   446). CI 7038e893 + CI commit baru diverifikasi per head_sha
   API; API unauth rate-limit = retry sesudah reset terbaca
   dari header, badge bukan bukti (155).

## Edge cases

- Mention nama duplikat ambigu / query `:`/`/`: perilaku lama
  utuh (tidak ada baris mention), label baru tidak menghidupkan
  baris yang seharusnya tidak ada.
- textScaler 2-3x + nama panjang: baris tumbuh, label semantics
  utuh; chip label ellipsis visual, tooltip hapus tetap utuh.
- Status frame berubah: liveRegion mengumumkan teks baru;
  frame sama tidak mengumumkan ulang (label tidak berubah).
- Notice error dari riwayat lama: liveRegion hanya pada node
  error; tidak mengubah data/urutan transcript.
- Long-press semantics copy: teks utuh disalin (bukan cap
  20000 tampilan), sama seperti long-press sentuh.
- [SILENT] tetap tidak tampil/tidak terbaca; batch ini tidak
  menyentuh predicate/suppression-nya.

## Sisa final sesudah batch ini

Bubbles/@-picker wiring lebih dalam bila audit berikutnya
menemukan (pending-bubble label, seen-store seam), Agents/
Discover sisa, jurnal atomik TERAKHIR, APK ramping/signing/
tes HP, secure storage tetap Dart.
