# Hermes Prime — project settings / adopt / workspace discovery / composer a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md + README dibaca
utuh: WCAG 2.1/2.2 mobile — label/hint + reading order
1.3.1, color-only 1.4.1, contrast 1.4.3, resize 200%
1.4.4, reflow 1.4.10, touch target >=48dp Android 2.5.5,
name/role/value 4.1.2, status messages 4.1.3; decorative
di-hide, state diumumkan, grouping merge, gestur harus ada
padanan semantics) + flutter-dart-code-review penuh
(Semantics/ExcludeSemantics/MergeSemantics, semanticLabel,
tappable >=48, teks ikut skala sistem, const, no logic in
build, l10n accessor, mounted/context-after-await, no no-op
onPressed, widget test perilaku, analyze bersih, no
print/dynamic).
Graphify/konteks parent: ee894110 phone/mobile/chat a11y,
CI hijau 4/4. Pelajaran graphify dipakai: Semantics
(selected/expanded) polos tidak nempel ke node tombol tanpa
merge/label eksplisit; MergeSemantics menelan aksi trailing
(label eksplisit + ExcludeSemantics visual, aksi trailing
di luar node label); Tooltip saja tidak memberi label node
(probe batch ini: label kosong, tooltip di properti
tooltip) maupun button role; CheckboxListTile judul dan
checked dua node, MergeSemantics tidak menembus boundary;
SemanticsHandle dispose eksplisit; analyze penuh
--fatal-infos sebelum push; push fork ls-remote; CI per
head_sha bukan badge; label semantics berubah = cek
ekspektasi tes lama.

Probe semantics sebelum spec dikunci (tes sementara,
dihapus sesudahnya): ListTile menggabung title|subtitle
(+leading semanticLabel) jadi satu node; HermesCard
InkWell adopt menggabung nama|subtitle tapi button=false;
PopupMenuButton label kosong + tooltip + expanded, item
menu button 48 tapi check terpilih tidak diumumkan;
CheckboxListTile checked tanpa nama; ExpansionTile judul
tap tanpa button/expanded, node live "Collapsed" terpisah;
voice paused/dismiss/start button berlabel tapi TANPA aksi
tap semantics (excludeSemantics tanpa onTap) dan paused
44dp; composer meter sudah button+expanded+label gabungan;
Status popup label "Status" expanded tapi button=false.
Pola fix terprobe: Semantics(selected,label) di dalam
PopupMenuItem + ExcludeSemantics visual menempel ke node
item (button, 48, tap jalan); Semantics(button,expanded,
label) sebagai title ExpansionTile + ExcludeSemantics
title/subtitle visual menempel ke node tile, children
tetap hidup; Semantics(container,button,label,onTap
showButtonMenu via GlobalKey<PopupMenuButtonState>) +
ExcludeSemantics popup membuka menu dari aksi semantics
dan pilihan kembali ke onSelected lama.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/toggle/adopt/scan/hide/
  filter/apply/undo/set-active/appearance/add-folders/
  composer-toggle/reset/reference-insert-remove/voice/
  slash-accept baru: semua handler visual persis lama.
  Semantics onTap memanggil handler visual sama (menu:
  showButtonMenu membuka menu yang sama, onSelected lama).
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  `loading`, `refresh`, `close`, `active`, `appearance`,
  `folders`, judul/subtitle/status/hint data itu sendiri
  sebagai bagian label gabungan.
- Nol Rust baru: plan Rust keempat permukaan dipakai apa
  adanya. Komposisi label semantics = presentasi Dart,
  pola batch sebelumnya. Pengecualian ukuran murni Dart:
  slash row extent 36/37 -> minimum 48 (konstanta layout,
  bukan keputusan plan).

## Audit (sebelum batch)

Sudah ada: failure project-settings + discovery liveRegion,
folder row primary|path|label satu node, picker
title|subtitle satu node, field berlabel labelText+helper,
adopt LoadingSkeleton label loading, adopt tile label
gabungan, discovery header policy/repositories + loading
label + repo row minTileHeight 48 + hide tooltip menyebut
root, composer meter button+expanded+label, reference row
mention berlabel kind + minTileHeight 48, voice indicator
liveRegion label elapsed, slash container label + row
button+selected.

Celah project settings:
1. Judul AppBar bukan header (1.3.1); refresh IconButton
   label kosong (tooltip saja, 4.1.2); progress bar busy
   tanpa semanticsLabel (4.1.3).
2. Identity: nama|id satu node tapi Chip Active node anak
   terpisah; Set active generik tidak menyebut project,
   tinggi ikut tema saja (4.1.2/2.5.5).
3. Appearance/Folders heading teks lepas bukan header.
4. Picker popup label kosong (tooltip Choose Icon/Colour),
   nilai terpilih tidak di node tombol; item menu check
   terpilih hanya ikon, selected tidak diumumkan
   (1.4.1/4.1.2). Mark ikon leading ikut node baris.
5. Add folders ikon+label, minimumSize tidak eksplisit.

Celah adopt sheet:
6. Judul sheet bukan header; close label kosong (tooltip).
7. Notice unsupported/failed/none/error: ikon+pesan node
   lepas, perubahan status tidak diumumkan (4.1.3).
8. Folder tile tap tanpa button role; folder terdaftar
   tanpa state disabled (subtitle sudah kata, tapi node
   tidak enabled=false) (4.1.2).
9. Submit minimumSize tidak eksplisit; delete tidak ada di
   sini. Path error errorText di field (tetap).

Celah workspace discovery:
10. Judul AppBar bukan header; refresh label kosong.
11. Policy: scanning/roots/excluded/hint/cached-note node
    teks lepas berurutan (1.3.1 grouping).
12. Scan button minimumSize tidak eksplisit, ikon visual.
13. ExpansionTile filter + hidden: judul tap tanpa
    button/expanded (probe); Apply TextButton minimumSize
    tidak eksplisit; Undo hide generik tidak menyebut path
    (probe rect teks 18dp) (4.1.2/2.5.5); hide IconButton
    label kosong (tooltip menyebut root).
14. Empty/no-match teks bukan status liveRegion (4.1.3).

Celah composer:
15. Status sheet: judul bukan header; CheckboxListTile
    checked tanpa nama (judul node sendiri, probe);
    reset ListTile sudah button tapi minTileHeight tidak
    eksplisit.
16. Status menu popup button=false; item check ✓ teks +
    Not reported, checked/selected tidak diumumkan.
17. Breakdown loading/empty teks bukan liveRegion.
18. Reference InputChip delete tooltip generik "Remove
    reference" tidak menyebut chip mana; chip menu
    copy/remove ListTile minTileHeight tidak eksplisit,
    tanpa judul chip (butuh visual baru / kunci — sisa).
19. Voice: paused continue 44dp + tanpa aksi tap
    semantics; dismiss/start/stop/cancel button berlabel
    tanpa aksi tap semantics; stop/cancel minimumSize
    tidak eksplisit; status visual ikon+teks duplikat node
    live label elapsed (2.5.5/4.1.2/4.1.3).
20. Slash suggestions: row extent max(36, scale(17)+20)
    = 37dp pada skala 1.0 (<48, 2.5.5); row label dari
    teks anak (label+skill+description) tanpa label
    eksplisit satu node; loading/empty teks bukan
    liveRegion.

## Rencana batch

1. project_settings_view: judul AppBar Semantics
   (container,header,label)+Exclude; refresh Semantics
   (container,button,label refresh,onTap handler sama
   bila enabled)+Exclude IconButton; progress
   semanticsLabel `loading`; failure Semantics(container,
   liveRegion,label)+Exclude; identity aktif Semantics
   (container,label nama·id·Active)+Exclude ListTile,
   belum aktif identity node nama·id + Set active
   Semantics(container,button,label `Set active · nama`,
   onTap handler sama)+Exclude OutlinedButton
   minimumSize 48; Appearance/Folders header; picker
   leading mark ExcludeSemantics, popup Semantics
   (container,button,label `Choose X · nilai`,onTap
   showButtonMenu via GlobalKey per label, enabled ikut
   busy)+Exclude PopupMenuButton (key ValueKey lama
   diganti GlobalKey tersimpan di State per label supaya
   menu tidak meminjam target/baris lain — onSelected
   tetap closure baris yang sama), item Semantics
   (selected,label nilai)+Exclude visual; Add folders
   minimumSize 48 + ikon ExcludeSemantics.
2. adopt sheet: judul header; close Semantics(button,
   label close,onTap pop sama)+Exclude; _Notice Semantics
   (container,liveRegion,label message)+Exclude visual;
   _FolderTile Semantics(container,button bila enabled,
   enabled, label nama·subtitle, onTap handler sama bila
   enabled)+Exclude HermesCard; submit minimumSize 48.
3. workspace discovery: judul header; refresh/hide
   Semantics(button,label tooltip lama,onTap sama)+
   Exclude; policy teks satu node Semantics(container,
   label gabungan)+Exclude (scan button di luar node),
   scan minimumSize 48 + ikon Exclude; ExpansionTile
   title Semantics(button,expanded state lokal dari
   onExpansionChanged,label judul·subtitle)+Exclude
   title/subtitle visual, minTileHeight 48; Apply
   minimumSize 48; Undo hide Semantics(button,label
   `Undo hide · path`,onTap sama)+Exclude TextButton
   minimumSize 48; empty/no-match Semantics(container,
   liveRegion,label)+Exclude.
4. composer context status: sheet judul header; checkbox
   Semantics(container,checked,label judul·subtitle,
   onTap toggle sama)+Exclude CheckboxListTile (key
   tetap); reset minTileHeight 48; status menu jadi
   Stateful GlobalKey, Semantics(container,button,label
   Status,onTap showButtonMenu)+Exclude popup, item
   Semantics(checked visible,label label·Not reported
   bila ada)+Exclude visual (✓ tetap visual); breakdown
   loading/empty liveRegion container label.
5. composer reference assist: delete tooltip
   `Remove reference · chip.raw`; chip menu ListTile
   minTileHeight 48.
6. voice controls: stop/cancel/continue/dismiss/start
   Semantics onTap handler sama (continue/start hanya
   bila enabled, enabled flag ikut), stop/cancel
   minimumSize 48, paused minHeight 44->48, status visual
   ExcludeSemantics (label live elapsed tetap satu node).
7. slash suggestions: _rowExtent minimum 48; row
   Semantics(container,button,selected,label
   label·Skill bila skill·description,onTap accept
   sama)+Exclude InkWell visual; loading/empty
   Semantics(container,liveRegion,label)+Exclude teks.
8. Tes baru
   `test/project_adopt_discovery_composer_a11y_test.dart`:
   - Adopt fixture stub: header judul, close button label,
     tile ledger button+label+tap adopt, tile known
     enabled=false bukan button, submit >=48; notice
     unsupported liveRegion.
   - Composer: paused button tap aksi semantics + rect
     >=48, start button tap semantics; context status
     sheet checkbox checked berlabel + tap toggle, header
     Status; breakdown loading liveRegion (expanded).
   - Project settings + workspace discovery: fixture
     socket pola tes lama bila terjangkau ringkas; header
     judul/appearance, picker button label Choose Icon ·
     Default + menu item selected, Set active · Alpha
     >=48; discovery header, policy satu node, filter
     button+expanded, hide button label, scan >=48.
   - Slash: permukaan penuh butuh gateway scope; yang
     terjangkau fixture ringan dibuktikan bila ada seam,
     sisanya analyze + pola identik + regresi slash,
     dicatat belum terbukti widget.
   - SemanticsHandle dispose eksplisit.
9. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal;
   self-review checklist kedua skill (reviewer independen
   tidak ada di depth 2/2 — kuota 15+15 tidak terpenuhi,
   jujur).
10. Push fork main + rust-transcript-redaction, ls-remote
    verifikasi sama persis. CI commit baru diverifikasi
    per head_sha API; badge bukan bukti. Kejar 4/4.

## Edge cases

- Picker GlobalKey per label: dua picker (Icon/Colour)
  kunci beda; rebind project/owner, State sama, menu
  terbuka tetap closure onSelected baris saat dibuka —
  perilaku lama ValueKey((_target,_settings,label))
  memaksa widget baru saat target berubah; GlobalKey
  mempertahankan State popup. onSelected closure menangkap
  target/settings baris build terakhir sebelum menu dibuka;
  _change sendiri memagar target/displayed basi
  (psvChangeBlocked), jadi gestur basi tidak menulis.
  Dicatat, regresi project_settings_view membuktikan.
- Status menu Stateful: layout berubah saat menu terbuka,
  itemBuilder membaca widget.layout terbaru; onSelected
  lama juga membaca layout saat dipilih. Sama.
- ExpansionTile expanded state lokal: onExpansionChanged
  satu-satunya jalur visual; semantics tap memanggil tap
  tile visual yang sama (node menempel ke tile), state
  mengikuti callback. InitiallyExpanded false semua.
- Notice liveRegion: unsupported/failed/none muncul
  sesudah scan selesai = status message sah; error adopt
  sama. Bukan per rebuild (label hanya berubah saat
  state berubah).
- Policy satu node: roots/excluded multiline masuk label
  gabungan; visual ellipsis tidak ada, teks tetap.
- Slash extent 48: overlay maxHeight + scroll marked
  memakai _rowExtent yang sama, konsisten; baris lebih
  tinggi di desktop juga (target sentuh menang, pola
  sidebar touch sheet; desktop compact dikorbankan di
  permukaan ini karena baris memang bisa di-tap).
- Voice live elapsed: label berubah tiap detik =
  pengumuman liveRegion tiap detik adalah perilaku lama;
  batch ini hanya menghapus node visual duplikat, tidak
  mengubah frekuensi. Sisa: butuh keputusan produk/kunci
  label tanpa elapsed.
- textScaler besar: minimumSize/minHeight bukan clip;
  label gabungan boleh panjang, visual ellipsis tetap.

## Sisa final sesudah batch ini

Star label bukan kata kerja (butuh kunci l10n baru);
chip menu tanpa judul chip + voice live elapsed per detik
+ path error adopt (keputusan/kunci); permukaan lain
belum diaudit (media cards, failure recovery card, queue
bar, project detail/pane/root settings card); jurnal
atomik TERAKHIR; APK ramping/signing/tes HP; secure
storage Dart.
