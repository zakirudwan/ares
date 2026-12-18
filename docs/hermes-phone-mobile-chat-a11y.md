# Hermes Prime — phone_use_settings / mobile connector / chat_view a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md dibaca utuh: WCAG
2.1/2.2 mobile — label/hint + reading order 1.3.1, color-only
1.4.1, contrast 1.4.3, resize 200% 1.4.4, reflow 1.4.10, touch
target >=48dp Android 2.5.5, name/role/value 4.1.2, status
messages 4.1.3; decorative di-hide, state diumumkan, grouping
merge, custom/long-press action harus ada padanan semantics) +
flutter-dart-code-review penuh (Semantics/ExcludeSemantics/
MergeSemantics, semanticLabel, tappable >=48, teks ikut skala
sistem, const, no logic in build, l10n accessor, mounted/
context-after-await, no no-op onPressed, widget test perilaku,
analyze bersih, no print/dynamic).
Graphify/konteks parent: aa5b289c (sidebar action menu fix,
CI hijau 4/4) di atas ecc095ce more/main-nav/projects.
Pelajaran graphify dipakai: Semantics(selected/expanded) polos
tidak nempel ke node tombol tanpa merge/label eksplisit;
MergeSemantics menelan aksi trailing (pakai label eksplisit +
ExcludeSemantics visual, aksi trailing di luar node label);
Tooltip saja tidak memberi button role; SemanticsHandle
dispose eksplisit; analyze penuh --fatal-infos sebelum push;
push fork ls-remote; CI per head_sha bukan badge; label
semantics berubah = cek ekspektasi tes lama.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/toggle/pair baru: master +
  kategori + allow-without-asking, disclosure agree/decline,
  buka access settings, reset disclosures, clear activity,
  pair/unpair/refresh/link connector, rename, retry/sign-in
  banner, attach/model/dictate/voice-live/send/stop, copy/
  read-aloud/report/retry pesan, disclosure thinking/tools,
  tool row, system/command card expand+copy, approval/
  clarify/secret/save-login persis jalur lama. Semantics
  onTap/onLongPress memanggil handler visual sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  `loading`, `ng_rename_chat`, `ng_copy`, `ng_remove`,
  `ng_running`, `ng_subagent_failed`, `ng_goal_blocked`,
  judul/status/subtitle/hint data itu sendiri sebagai bagian
  label gabungan.
- Nol Rust baru: plan Rust phone_use/mobile_connector/
  chat_view dipakai apa adanya. Komposisi label semantics =
  presentasi Dart, pola batch sebelumnya.

## Audit (sebelum batch)

Sudah ada: NgSectionLabel header, NgRow button+label+48dp
(access + audit rows), NgPill button/display label, status
line chat liveRegion satu node, notice error liveRegion,
loading-older spinner berlabel, command running spinner
berlabel, user bubble copy long-press semantics + pending
value, clarify choice button+checked+selected+48dp, input
panel judul header+liveRegion, IconButton tooltip bawaan
(appbar/composer), InputChip label nama file.

Celah phone_use_settings (+ remote guide):
1. Judul AppBar + intro heading teks lepas bukan header
   (1.3.1); spinner awal tanpa semanticsLabel (4.1.3).
2. Guide link TextButton padding nol target <48dp, ikon
   ikut semantics. Reset disclosures + clear activity
   TextButton trailing <48dp.
3. Access row trailing "Open" generik tidak menyebut akses
   mana + <48dp (4.1.2/2.5.5); ikon status ok/fix hanya
   bentuk+warna di NgRow (subtitle sudah kata, tapi trailing
   tetap generik).
4. SwitchListTile/CheckboxListTile: node judul/subtitle
   terpisah dari node toggled/checked tanpa nama (terbukti
   tes semantics; MergeSemantics tidak menembus boundary
   switch) — nama dan state harus satu node. Kategori
   secondary ikon ikut semantics; allow-without-asking
   CheckboxListTile dense target <48dp.
5. Audit row ikon check/block = allowed/blocked hanya
   ikon+warna, tidak di label (1.4.1/4.1.2).
6. Disclosure dialog aksi <48dp. Guide page: judul bukan
   header, spinner tanpa label, error load bukan liveRegion.

Celah mobile connector:
7. Judul kartu bukan header; status pill + hint node lepas,
   perubahan status (Checking→Paired/Not paired/Relay
   offline/Not installed) tidak diumumkan (4.1.3), tone
   warna penguat tanpa kata gabungan judul·status.
8. Action error teks danger bukan liveRegion (4.1.3/1.4.1).
9. Pair/unpair button tinggi bawaan <48dp, ikon ikut
   semantics, spinner busy tanpa label; link/refresh
   `_flush` minimumSize 40dp <48dp (2.5.5).

Celah chat_view:
10. Judul AppBar GestureDetector rename telanjang: tanpa
    button role/hint, judul+subtitle node lepas, status
    koneksi subtitle warna saja (1.3.1/1.4.1/4.1.2).
11. Connection banner bukan liveRegion, retry/sign-in
    TextButton <48dp. Usage sheet judul bukan header, baris
    label/nilai node lepas, context bar panjang saja tanpa
    label/nilai kata (1.4.1).
12. Dialog switch-model + edit-antrean aksi <48dp; field
    edit tanpa label semantics (3.3.2/4.1.2).
13. Transcript loading spinner tanpa label; history error
    NgEmpty bukan liveRegion. Composer preparing spinner
    tanpa label; InputChip delete tanpa tooltip nama file;
    voice-live long-press (sheet engine) hanya gestur,
    tanpa padanan semantics (2.5.1/4.1.2).
14. System card InkWell tanpa button/expanded/label
    gabungan, ikon+judul+time+preview node lepas, copy
    long-press tanpa hint/action semantics, tinggi <48dp.
    Command card label generik saja (command/status/expanded
    tidak diumumkan), copy sama, tinggi <48dp.
15. User footer edit/restore + failure retry TextButton
    <48dp; failure teks danger bukan liveRegion.
16. Assistant _ActionIcon compact target <48dp (2.5.5).
    _Disclosure (thinking/tools) InkWell tanpa button/
    expanded, ikon/chevron/spinner ikut semantics, <48dp.
    _ToolRow InkWell tanpa button/expanded/label gabungan,
    status running/failed ikon+warna saja, <48dp; tanpa
    body tetap node lepas.
17. Input panel: pertanyaan clarify bukan header; approval/
    clarify/secret/save-login aksi <48dp; secret field
    tanpa label/hint semantics.

## Rencana batch

1. phone_use_settings: judul AppBar + intro heading
   Semantics(header,label)+ExcludeSemantics; spinner
   semanticsLabel `loading`; guide link minimumSize 48 +
   ikon ExcludeSemantics; reset/clear minimumSize 48;
   master/kategori Semantics(container,toggled,label
   judul·subtitle,onTap handler sama)+ExcludeSemantics
   tile; allow Semantics(container,checked,label,onTap
   sama); access trailing Semantics(button,label `Open · title`,
   onTap handler sama)+ExcludeSemantics TextButton
   minimumSize 48; kategori secondary ikon ExcludeSemantics;
   allow CheckboxListTile dibungkus ConstrainedBox
   minHeight 48; audit NgRow semanticLabelSuffix
   allowed=`ng_running`? tidak — pakai kata hasil yang ada:
   blocked=`ng_goal_blocked`, allowed tanpa suffix palsu
   (result ok sudah di subtitle); disclosure aksi
   minimumSize 48.
   Catatan audit: suffix hanya saat blocked supaya tidak
   mengarang kata "allowed" tanpa kunci; ikon check tetap
   visual, subtitle result membawa kata.
2. phone_use_remote_guide: judul header, spinner label
   `loading`, error Semantics(liveRegion,label)+Exclude.
3. mobile_connector_card: judul header; status pill
   Semantics(liveRegion,label `status · hint`)+Exclude
   pill visual; action error liveRegion; pair/unpair/link/
   refresh minimumSize tinggi 48 (`_flush` 40→48), ikon
   ExcludeSemantics, spinner busy semanticsLabel `loading`.
4. chat_view appbar/banner/usage/dialog: judul Semantics
   (header, button bila rename bisa, label judul·subtitle,
   hint `ng_rename_chat`, onTap _rename)+Exclude visual;
   banner Semantics(liveRegion,label teks)+Exclude teks,
   aksi minimumSize 48; usage judul header, baris satu node
   label `k · v`, context bar semanticsLabel+semanticsValue
   rasio; dialog aksi minimumSize 48, field edit
   decoration labelText judul dialog.
5. chat_view transcript/composer: loading spinner label;
   history error NgEmpty liveRegion; preparing spinner
   label; InputChip deleteButtonTooltipMessage
   `ng_remove · nama`; voice-live Semantics(onLongPress
   handler sama, hint voice_engine_title) membungkus
   IconButton (merge ke node tombol).
6. chat_view kartu/baris: system/command Semantics(button
   bila expand bisa, expanded, label gabungan, hint
   `ng_copy`, onLongPress handler sama) + Exclude header/
   preview, body expanded SelectableText tetap node sendiri,
   ConstrainedBox minHeight 48; user footer/failure aksi
   minimumSize 48, failure Semantics(liveRegion,label);
   _ActionIcon constraints 48x48; _Disclosure Semantics
   (button,expanded,label,onTap sama)+Exclude isi+
   minHeight 48; _ToolRow Semantics(button bila body,
   expanded bila body, label nama·detail·status·durasi,
   onTap sama)+Exclude isi+minHeight 48, body expanded di
   luar node label.
7. chat_view input panel: pertanyaan Semantics(header,
   label)+Exclude; semua aksi minimumSize 48; secret
   NgField hint judul request.
8. Tes baru `test/phone_mobile_chat_a11y_test.dart`:
   - Phone fixture (pola phone_use_settings_test): header
     judul/intro, master toggled node, guide link rect
     >=48, sesudah master on: kategori switch node berlabel,
     access Open node button label menyebut akses + rect
     >=48, audit blocked label mengandung Blocked.
   - Mobile connector fixture (pola card test): header
     judul, status liveRegion label Not paired·hint, pair +
     link rect >=48.
   - Chat: permukaan penuh butuh gateway scope/model berat;
     yang terjangkau fixture ringan dibuktikan di sini bila
     ada seam, sisanya analyze + pola identik batch
     sebelumnya + regresi terkait, dicatat belum terbukti
     widget. (Disclosure/tool/system/command private —
     tidak diekspos hanya demi tes.)
   - SemanticsHandle dispose eksplisit.
9. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal; self-review
   checklist kedua skill (reviewer independen tidak ada di
   depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
10. Push fork main + rust-transcript-redaction, ls-remote
    verifikasi sama persis. CI commit baru diverifikasi per
    head_sha API; badge bukan bukti. Kejar 4/4.

## Edge cases

- Access row: node row + node Open dua aksi sama tujuan —
  disengaja (trailing visual memang tombol sendiri), label
  Open menyebut akses supaya tidak generik; jangan merge.
- Status connector liveRegion: label berubah hanya saat
  state/hint berubah (pair/unpair/refresh selesai), bukan
  per rebuild; hint paired berisi received/shown yang bisa
  berubah saat push masuk — pengumuman status+counter saat
  berubah adalah status message yang sah (4.1.3), bukan
  spam per frame.
- Judul chat rename: chat baru onTap null = header saja,
  bukan button palsu. Subtitle koneksi masuk label supaya
  warna warning bukan satu-satunya sinyal.
- System/command expanded body: SelectableText tetap bisa
  dibaca/dipilih; label node hanya header+preview, body
  tidak ditelan.
- Tool row tanpa body: label satu node, bukan button.
  Disclosure busy: label running tool sudah kata; spinner
  exclude.
- textScaler besar: minHeight/minimumSize bukan clip;
  label gabungan boleh panjang, visual ellipsis tetap.
- _ActionIcon 48dp menaikkan footer assistant; Wrap yang
  sudah ada menampung, tes layout regresi yang membuktikan.

## Sisa final sesudah batch ini

Star label bukan kata kerja (butuh kunci l10n baru);
permukaan lain belum diaudit (project settings/adopt sheet,
workspace discovery, subkomponen chat: session dock sudah,
composer context status, slash suggestions, media cards,
failure recovery card, queue bar); jurnal atomik TERAKHIR;
APK ramping/signing/tes HP; secure storage Dart.
