# Hermes Prime — media cards / failure recovery / queue bar a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md dibaca utuh:
WCAG 2.1/2.2 mobile — label/hint + reading order 1.3.1,
color-only 1.4.1, contrast 1.4.3, resize 200% 1.4.4,
reflow 1.4.10, touch target >=48dp Android 2.5.5,
name/role/value 4.1.2, status messages 4.1.3; decorative
di-hide, state diumumkan, grouping merge, gestur harus ada
padanan semantics) + flutter-dart-code-review penuh
(Semantics/ExcludeSemantics/MergeSemantics, semanticLabel,
tappable >=48, teks ikut skala sistem, const, no logic in
build, l10n accessor, mounted/context-after-await, no no-op
onPressed, widget test perilaku, analyze bersih, no
print/dynamic).
Graphify/konteks parent: 6008b473 project/adopt/discovery/
composer a11y, CI hijau 4/4; sisa final spec itu persis
trio ini. Pelajaran graphify dipakai: Semantics polos tidak
nempel ke node tombol tanpa merge/label eksplisit;
MergeSemantics menelan aksi trailing (label eksplisit +
ExcludeSemantics visual, aksi trailing di luar node label);
Tooltip saja tidak memberi label node (label kosong, tooltip
di properti tooltip); SemanticsHandle dispose eksplisit;
analyze penuh --fatal-infos sebelum push; push fork
ls-remote; CI per head_sha bukan badge; label semantics
berubah = cek ekspektasi tes lama (core_release_l10n
find.byTooltip queue: tooltip visual TIDAK diubah, label
semantics yang ditambah — pola sama media download/share).

Probe semantics sebelum spec dikunci (tes sementara,
dihapus sesudahnya): queue label "2 queued — paused" teks
lepas bukan header/live; Resume button label 48dp tapi
generik; row text + uncertain dua node lepas; send/edit/
remove IconButton compact 40dp, label kosong tooltip saja,
generik tidak menyebut prompt mana, send uncertain tooltip
= teks uncertain bukan aksi, edit canEdit=false enabled
sudah false. Failure: message teks lepas bukan header/live;
dismiss label kosong tooltip Dismiss 48dp; omitted +
switch-no-retry teks lepas; action button label dari teks
48dp (tema, minimumSize tidak eksplisit); Details/Hide
details button tapi expanded=none; diagnostics
SelectableText value node tanpa label; copy label dari teks.
Media txt: ListTile menggabung filename|subtitle satu node,
trailing download/share label kosong tooltip saja 48dp
generik tidak menyebut file; image InkWell + attachmentImage
tanpa semanticLabel; leading progress tanpa semanticsLabel;
subtitle feedback/progress perubahan tidak diumumkan.
Audio preview (di dalam card): loading sudah Semantics
label, seek Slider sudah Semantics label, tapi play/pause/
retry label kosong tooltip saja, failed teks bukan live,
position teks lepas.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/edit/remove/resume/retry/
  compress/switch/new-session/dismiss/copy/open-preview/
  download/share/play/seek baru: semua handler visual persis
  lama. Semantics onTap memanggil handler visual sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  tooltip/label aksi itu sendiri, `loading`, `dismiss`,
  `cancel`, `composer_failure_retry_at`, judul/subtitle/
  message/row-text/filename data itu sendiri sebagai bagian
  label gabungan.
- Nol Rust baru: plan Rust ketiga permukaan (mac/frc/apd/
  aap) dipakai apa adanya. Komposisi label semantics =
  presentasi Dart, pola batch sebelumnya. Pengecualian
  ukuran murni Dart: queue icon constraints minimum 48
  (konstanta layout, bukan keputusan plan).

## Audit (sebelum batch)

Sudah ada: media tile filename|subtitle satu node +
trailing terpisah, audio loading/seek label, failure action
label teks + dismiss tooltip, queue count label l10n +
edit disabled enabled=false, semua handler.

Celah media cards (`media_artifact_card.dart` +
`AttachmentActions` card branch + audio preview):
1. Image InkWell tap tanpa nama/role eksplisit (4.1.2);
   gambar tanpa semanticLabel (1.1.1).
2. Tile: opening state enabled tidak eksplisit di node;
   leading ikon dekoratif + progress tanpa label loading;
   subtitle feedback (saved/failed/dll) perubahan status
   tidak diumumkan (4.1.3). Progress persen TIDAK live
   (pengumuman per persen = spam; teks tetap di label tile).
3. Download/share label kosong (tooltip), generik tidak
   menyebut file mana bila banyak card (4.1.2).
4. Audio play/pause/retry label kosong (tooltip), generik;
   failed teks bukan liveRegion (4.1.3); position teks
   lepas (tetap: berubah per detik, live = spam — sisa
   keputusan produk, pola voice elapsed).

Celah failure recovery (`failure_recovery_card.dart`):
5. Message bukan header, kemunculan card tidak diumumkan
   (1.3.1/4.1.3); omitted account-only teks lepas terpisah
   dari message (grouping 1.3.1).
6. Dismiss label kosong (tooltip), generik antar-card.
7. Action/cancel/copy/dialog button minimumSize tidak
   eksplisit (48 dari tema saja, 2.5.5).
8. Retry terjadwal (_firesAt): tidak ada teks/semantics
   yang mengumumkan retry akan jalan jam berapa (4.1.3);
   Cancel generik.
9. Details toggle expanded tidak diumumkan (4.1.2);
   switch-no-retry note teks lepas bukan status.
10. Diagnostics SelectableText value tanpa label (tetap:
    ExcludeSemantics akan membunuh aksi seleksi/copy
    semantics; label gabungan butuh pola terprobe — sisa).

Celah queue bar (`client_held_queue_bar.dart`):
11. Count/parked label bukan header, perubahan count/
    parked tidak diumumkan (1.3.1/4.1.3); Resume generik
    tidak menyebut queue mana, minimumSize tidak eksplisit.
12. Row text + delivery-uncertain dua node lepas (1.3.1).
13. Send/edit/remove 40dp compact (<48, 2.5.5), label
    kosong tooltip, generik tidak menyebut prompt mana;
    send uncertain namanya teks uncertain, bukan aksi kirim.

## Rencana batch

1. Queue bar: label Semantics(container,header,liveRegion,
   label)+Exclude teks; Resume Semantics(container,button,
   label `Resume · <count label>`,onTap onResume sama)+
   Exclude TextButton minimumSize 48; row teks Semantics
   (container,label text[·uncertain])+Exclude kolom teks;
   send/edit/remove Semantics(container,button,enabled,
   label `<tooltip aksi> · <row.text>`,onTap handler sama
   bila enabled)+Exclude IconButton constraints min 48x48
   (tooltip visual tetap persis; send uncertain label aksi
   = send_queued_prompt lama · uncertain · text supaya
   nama = aksi + peringatan, bukan peringatan saja).
2. Failure card: message+omitted satu node Semantics
   (container,header,liveRegion,label gabungan)+Exclude
   visual; dismiss Semantics(container,button,label
   `Dismiss · message`,onTap sama)+Exclude IconButton;
   action Filled/Text + cancel + copy + dialog button
   minimumSize 48 eksplisit; terjadwal: Semantics
   (container,liveRegion,label composer_failure_retry_at
   (formatResetClock(_firesAt~/1000))) membungkus Cancel
   yang di-Exclude dari node live tapi button-nya node
   sendiri berlabel `Cancel · <retry_at>`; details toggle
   Semantics(container,button,expanded:_details,label
   Details/Hide details,onTap toggle sama)+Exclude
   TextButton minimumSize 48; switch-no-retry Semantics
   (container,liveRegion,label)+Exclude teks; copy
   Semantics(container,button,label `Copy diagnostics ·
   message`,onTap clipboard sama)+Exclude TextButton.
3. Media card: image Semantics(container,button,enabled:
   !opening,label `filename · Tap to preview`,onTap
   _openPreview sama bila enabled)+Exclude InkWell;
   tile title Semantics(container,button,enabled:!opening,
   label `filename · subtitle`,onTap sama bila enabled)+
   Exclude title teks, subtitle ExcludeSemantics, leading
   ikon ExcludeSemantics / progress semanticsLabel
   `loading`; feedback subtitle: node liveRegion terpisah
   Semantics(container,liveRegion,label feedback) sebagai
   subtitle visual yang di-Exclude (bila ListTile merge
   menelannya, fallback: label tile tetap memuat feedback
   + dicatat belum live — dibuktikan probe tes baru);
   AttachmentActions card: download/share Semantics
   (container,button,enabled,label `Download/Share ·
   filename`,onTap save/share sama bila enabled)+Exclude
   IconButton (tooltip visual tetap); non-card branch
   minimumSize 48 saja (label teks sudah ada).
4. Audio preview: play/pause/retry Semantics(container,
   button,enabled ikut ownerValidity,label tooltip lama,
   onTap _toggle sama bila enabled)+Exclude IconButton;
   failed Semantics(container,liveRegion,label)+Exclude
   teks. Seek/loading/position tidak diubah.
5. Tes baru `test/media_failure_queue_a11y_test.dart`:
   - Queue fixture 2 row (1 uncertain, 1 canEdit=false):
     header+live count, Resume button label+tap, row label
     gabungan uncertain, send/edit/remove button label
     menyebut prompt + rect >=48 + semantics tap jalan,
     edit disabled enabled=false tanpa aksi tap.
   - Failure fixture usage_window switchRetries=false:
     header+live message·omitted, dismiss label+tap,
     switch button >=48, note liveRegion, details
     expanded false->tap semantics->true + diagnostics
     muncul, copy label menyebut message.
   - Media fixture txt: tile button label filename·
     subtitle + semantics tap membuka preview (download
     dipanggil), download/share label menyebut filename
     >=48; image fixture (bytes PNG): image button label.
   - Audio: fixture card audio, play button label ada
     (loading selesai sesudah bytes) — bila seam bytes
     tidak terjangkau ringkas, dicatat + regresi audio.
   - SemanticsHandle dispose eksplisit.
6. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal
   (attachment_preview, failure_card_switch_note,
   client_held_queue_*, core_release_l10n, audio preview);
   self-review checklist kedua skill (reviewer independen
   tidak ada di depth 2/2 — kuota 15+15 tidak terpenuhi,
   jujur).
7. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis. CI commit baru diverifikasi per
   head_sha API; badge bukan bukti. Kejar 4/4.

## Edge cases

- Label gabungan memuat row.text/message/filename utuh:
  visual ellipsis tetap, label boleh panjang (pola batch
  sebelumnya). Prompt sangat panjang = label panjang;
  pemotongan butuh keputusan produk — sisa.
- Queue icon 48: baris lebih tinggi (40->48) di desktop
  juga; target sentuh menang (pola slash row batch lalu).
- Header+liveRegion satu node: count/message berubah =
  pengumuman status sah, bukan per rebuild (label hanya
  berubah saat state berubah).
- Retry terjadwal live label: _firesAt ms, formatResetClock
  menerima detik — bagi 1000. Label muncul sekali saat
  jadwal dibuat, hilang saat cancel/fire.
- Tile title Semantics di dalam ListTile: ListTile merge
  bisa menelan node title jadi node tile (button/label/
  enabled/onTap harus tetap terbukti di tes; trailing
  download/share harus tetap node sendiri + tap jalan).
  Bila merge menelan trailing/feedback live, restruktur
  minimum yang menjaga visual + dicatat di spec hasil.
- textScaler besar: minimumSize/constraints bukan clip.
- Audio enabled: ownerValidity null = disabled visual lama
  (_aapValidity); semantics enabled mengikuti persis.

## Sisa final sesudah batch ini

Diagnostics selectable label + audio position per detik +
label prompt panjang (keputusan/kunci); preview dialog
penuh (judul header, close label, feedback live, video/
document preview controls); permukaan lain belum diaudit
(project detail/pane/root settings card, gateway queue
screen); jurnal atomik TERAKHIR; APK ramping/signing/tes
HP; secure storage Dart.

## Hasil implementasi (18 Des 2026, belum commit/push)

Diimplementasikan persis rencana 1-5 di 5 file:
`client_held_queue_bar.dart`, `failure_recovery_card.dart`,
`media_artifact_card.dart`, `attachment_preview_dialog.dart`
(AttachmentActions), `attachment_audio_preview.dart` +
tes baru `test/media_failure_queue_a11y_test.dart` (6 tes).
Display/semantics-only: semua handler visual lama persis,
semantics onTap memanggil handler sama; remote execution
tetap Off; jurnal atomik tidak disentuh; nol l10n baru;
nol Rust baru; 2 PNG dirty tidak disentuh/tidak di-stage.

Bukti lokal:
- Tes baru 6/6: queue header+live count, Resume bernama+tap,
  row gabungan uncertain, send/edit/remove bernama prompt
  >=48 + semantics tap jalan, edit canEdit=false enabled
  false tanpa aksi tap; failure header+live message·omitted,
  dismiss bernama+tap, switch >=48, note liveRegion, details
  expanded false->semantics tap->true + diagnostics muncul,
  copy bernama message; retry terjadwal liveRegion retry_at
  + Cancel bernama retry_at + tap membatalkan; media txt tile
  button filename·subtitle, download/share bernama filename
  >=48, semantics tap download -> feedback "File saved"
  liveRegion terbukti (ListTile TIDAK menelan node feedback
  maupun trailing), semantics tap tile membuka preview;
  media image: image button + tile button dua node bernama
  sama, semantics tap image membuka preview; audio: Play
  button bernama >=48 -> semantics tap -> plays=1 -> Pause
  bernama -> tap -> pauses=1 (seam fixture audio terjangkau).
  SemanticsHandle dispose eksplisit di semua tes.
- Regresi terkait 81/81: attachment_preview,
  attachment_preview_routes, failure_card_switch_note,
  client_held_queue_toolbar, client_held_queue_uncertain,
  client_held_edit_race, core_release_l10n,
  attachment_audio_preview, audio_preview_presence.
- `flutter analyze --fatal-infos` penuh: No issues found.

Deviasi dari spec (satu, terbukti tes): queue IconButton
`visualDensity: compact` dibuang selain constraints min
48x48 — compact mengalahkan constraints (rect semantics
tetap 40dp, tes pertama gagal persis di situ); tanpa compact
rect >=48. Visual: area tombol 48, ikon 16 tetap di tengah,
baris lebih tinggi sesuai edge case spec.

Self-review checklist accessibility-testing (1.1.1 label
gambar, 1.3.1 header/grouping, 2.5.5 >=48, 4.1.2 name/role/
expanded/enabled, 4.1.3 live region count/message/note/
retry/feedback/failed; dekoratif di-Exclude; tooltip visual
tidak diubah) + flutter-dart-code-review (Semantics container
+ label eksplisit + ExcludeSemantics visual, aksi trailing di
luar node label, const, handler sama, analyze bersih).
Reviewer independen tidak ada di depth 2/2 — kuota 15+15
tidak terpenuhi, jujur. Commit/push/CI: menunggu parent.
