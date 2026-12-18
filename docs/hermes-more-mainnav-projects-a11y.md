# Hermes Prime — more_page / main nav / projects a11y (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (SKILL.md dibaca utuh: WCAG
2.1/2.2 mobile — label/hint + reading order 1.3.1, color-only
1.4.1, contrast 1.4.3, resize 200% 1.4.4, reflow 1.4.10, touch
target >=48dp Android 2.5.5, name/role/value 4.1.2, status
messages 4.1.3; decorative di-hide, state diumumkan, grouping
merge) + flutter-dart-code-review penuh (Semantics/
ExcludeSemantics/MergeSemantics, semanticLabel, tappable >=48,
teks ikut skala sistem, const, no logic in build, l10n accessor,
mounted/context-after-await, no no-op onPressed, widget test
perilaku, analyze bersih, no print/dynamic).
Graphify/konteks parent: 56ba67ce (tone-success pill +
models/insights/cloud/cert a11y), CI 3/4, APK main flaky
same-tree success — kejar 4/4 per head_sha commit baru.
Sisa dari spec lalu: more_page header/status, main_page nav,
projects. Batch ini ambil ketiganya: NgMorePage +
NgArchivedPage + NgConfigPage, nav utama = sessions_sidebar
(drawer/docked: search, filter, tiles, footer switcher,
action sheet/menu, gateway sheet) + brand landing recent,
projects = NgProjectsPage + ProjectsPane + ProjectDetailScreen
+ komponen bersama hermes_components (SectionHeader,
EmptyState, ErrorState) + NgPage/NgSecondaryButton.
Pelajaran graphify dipakai: Tooltip saja tidak memberi button
role; IgnorePointer tidak meng-exclude semantics; label
semantics berubah = update ekspektasi tes lama yang mengunci
label; SemanticsHandle dispose eksplisit; MergeSemantics
menelan button/selected (pakai Semantics label eksplisit +
ExcludeSemantics visual, aksi trailing di luar node);
analyze penuh --fatal-infos sebelum push; push fork
ls-remote; CI per head_sha bukan badge.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/switch/toggle baru: buka
  halaman More, restore arsip, save config, ganti gateway/
  profile, filter, aksi chat, buat/rename/archive/restore
  project, buka project/chat/file persis jalur lama.
  Semantics onTap memanggil handler visual sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  `loading`, `active`, `archived`, `project_actions`,
  `move_conversation`, `ng_restore`, `ng_config_file`,
  `server_profile_label`, status label gateway, judul/nama
  data itu sendiri sebagai bagian label gabungan.
- Nol Rust baru: plan Rust more/main/sidebar/projects dipakai
  apa adanya. Komposisi label semantics = presentasi Dart,
  pola batch sebelumnya.

## Audit (sebelum batch)

Sudah ada: NgRow button+label+48dp (seluruh menu More),
NgSectionLabel header, sidebar destination tiles button+
label+48dp, tile chat satu node button/selected/long-press,
search clear tooltip, ChoiceChip selected bawaan, ListTile/
TabBar/BackButton/FAB tooltip bawaan, StatusChip label,
LoadingSkeleton label `loading`, project dialog field
labelText, popup project tooltip generik.

Celah more_page:
1. NgPage judul AppBar teks lepas bukan header (1.3.1) —
   semua halaman NgPage kena, termasuk More/Archived/Config.
2. Archived: error NgEmpty bukan liveRegion (4.1.3), spinner
   tanpa semanticsLabel, Restore TextButton target <48dp dan
   label generik tidak menyebut chat mana (2.5.5/4.1.2).
3. Config: spinner tanpa label, error bukan liveRegion,
   Save TextButton <48dp, editor YAML TextField tanpa label
   semantics (decoration kosong, 4.1.2/3.3.2).

Celah main nav (sidebar + brand):
4. Search clear IconButton constraints 40x40 <48dp (2.5.5).
5. Error daftar + teks kosong filter: teks statis bukan
   liveRegion (4.1.3); load-more TextButton <48dp.
6. Footer: profile switcher + gateway switcher InkWell
   telanjang — tanpa button role, label/sublabel/dot status
   node lepas, dot warna saja (1.3.1/1.4.1/4.1.2); New chat
   FilledButton tinggi bawaan <48dp.
7. Gateway sheet: gateway terpilih hanya ikon radio +
   warna, tanpa selected semantics (1.4.1/4.1.2); ikon
   leading ikut semantics. Action sheet judul bukan header,
   ikon leading ikut semantics; action menu item 40dp (mouse/keyboard only;
   touch uses the sheet).
8. Brand recent: InkWell telanjang tanpa button role, ikon+
   judul+ago node lepas, tinggi ~46dp <48dp. NgSecondaryButton
   ikon tidak di-exclude (NgPrimaryButton sudah).

Celah projects:
9. SectionHeader judul bukan header, count badge node lepas
   (1.3.1); action TextButton <48dp.
10. EmptyState/ErrorState ikon ikut semantics, judul+pesan
    node lepas, ErrorState bukan liveRegion (4.1.3), tombol
    action/retry <48dp.
11. ProjectCard: HermesCard InkWell tanpa button role, glyph
    + nama + jumlah chat + deskripsi + path + chip Active
    node lepas (1.3.1/4.1.2); popup tooltip generik tidak
    menyebut project; kartu archived onTap no-op `(){}` —
    button palsu (flutter review: no no-op onPressed).
12. Offline banner + compatibility info + local space card:
    ikon + teks node lepas, banner bukan liveRegion.
    Discovery ListTile ikon leading ikut semantics.
13. Adopt FAB.small 40dp <48dp (2.5.5). Dialog archive/
    rename/create tombol aksi <48dp.
14. Detail: judul AppBar bukan header; busy spinner tanpa
    label; popup tooltip generik; session card judul+chip+
    preview node lepas tanpa button role, move tooltip
    generik; overview count + repo label/count node lepas,
    ikon ikut semantics; folder/activity card InkWell tanpa
    button role label gabungan; offline notice bukan
    liveRegion; lane ListTile ikon leading ikut semantics,
    ExpansionTile expanded bawaan Flutter (sudah benar).

## Rencana batch

1. widgets NgPage: judul Semantics(header, label title) +
   ExcludeSemantics teks visual. NgSecondaryButton ikon
   ExcludeSemantics (paritas NgPrimaryButton).
2. more_page: Archived error NgEmpty liveRegion, spinner
   semanticsLabel `loading`, Restore Semantics(button,
   label `ng_restore · judul`, onTap handler lama) +
   ExcludeSemantics TextButton + minimumSize tinggi 48.
   Config spinner label, error liveRegion, Save minimumSize
   48, editor decoration hintText `ng_config_file` (label
   semantics field; visual hanya saat kosong).
3. sessions_sidebar: clear constraints 48x48; error + kosong
   Semantics(liveRegion, label teks) + ExcludeSemantics
   visual; load-more minimumSize 48; footer profile/gateway
   Semantics(button, label gabungan, onTap handler lama) +
   ExcludeSemantics isi + ConstrainedBox minHeight 48;
   New chat minimumSize tinggi 48; gateway sheet ListTile
   selected + ikon ExcludeSemantics + minTileHeight 48;
   action sheet judul header + ikon exclude + minTileHeight
   48; action menu ikon exclude (height 40 dipertahankan:
   menu mouse/keyboard, sheet sentuh yang >=48dp; 48dp
   membuat menu flip ke atas tombol, tes posisi gagal).
4. brand recent: Semantics(button, label `judul · ago`,
   onTap sama) + ExcludeSemantics isi + minHeight 48.
5. hermes_components: SectionHeader Semantics(header,
   label `title · count?`) + ExcludeSemantics judul/count,
   action minimumSize 48; EmptyState ikon exclude, judul+
   pesan satu node label (liveRegion bila param baru true),
   action minimumSize 48; ErrorState sama tapi selalu
   liveRegion (termasuk .unsupported), retry minimumSize 48.
6. projects_pane: ProjectCard satu node Semantics(button
   bila onTap ada, selected=isActive, label nama·jumlah·
   deskripsi·path·active?, onTap sama) membungkus konten
   visual ter-exclude, popup di luar node dengan tooltip
   `project_actions · nama`; onTap jadi nullable, archived
   pass null (bukan no-op). Offline/compat/local-space satu
   node label (offline liveRegion), ikon exclude. Discovery
   ikon exclude + minTileHeight 48. Adopt FAB dibungkus
   SizedBox 48x48. Dialog aksi minimumSize 48.
7. projects_page + detail: judul AppBar header semantics;
   detail busy spinner semanticsLabel `loading`, popup
   tooltip `project_actions · judul`, delete ikon exclude;
   session card satu node button label judul·running?·
   preview, move IconButton tooltip `move_conversation ·
   judul` + constraints 48; overview card satu node label
   teks·count ikon exclude; repo header satu node label
   label·count ikon exclude; folder card button label path
   ikon/chevron exclude; activity card button label judul·
   waktu·status chip ter-exclude dari node; offline notice
   liveRegion ikon exclude; lane ListTile ikon exclude +
   minTileHeight 48.
8. Tes baru `test/more_mainnav_projects_a11y_test.dart`:
   - NgPage header + NgSecondaryButton ikon tidak dobel.
   - Sidebar fixture (pola seen_sidebar): footer gateway
     node button label nama·status + rect >=48, profile node
     bila tampil, filter chip selected, clear search rect
     >=48 sesudah ketik, destination tile button (regresi).
   - ProjectsPane fixture (pola projects_pane_test): kartu
     aktif satu node button selected label nama·path·Active,
     popup tooltip menyebut nama, SectionHeader header label
     judul·count, adopt FAB rect >=48 bila discovery ada,
     archived kartu bukan button.
   - Yang tidak terjangkau fixture ringan (archived/config
     butuh scope gateway, brand recent butuh model, detail
     butuh repository): dibuktikan analyze + pola identik
     batch sebelumnya + tes regresi terkait, dicatat belum
     terbukti widget.
   - SemanticsHandle dispose eksplisit.
9. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal; self-review
   checklist kedua skill (reviewer independen tidak ada di
   depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
10. Push fork main + rust-transcript-redaction, ls-remote
    verifikasi sama persis. CI commit baru diverifikasi per
    head_sha API; badge bukan bukti. Kejar 4/4; APK main
    flaky same-tree dicatat apa adanya bila kambuh.

## Edge cases

- Kartu project aktif + popup: popup tetap node sendiri,
  tidak ditelan label kartu; archived tanpa onTap bukan
  button tapi label tetap satu node, restore via menu.
- Gateway switcher status berubah (connecting/connected):
  label ikut state.label, bukan liveRegion (hindari spam
  tiap reconnect); dot tetap visual saja.
- Filter kosong liveRegion: muncul saat filter/query
  berubah, bukan per ketikan search (daftar hasil yang
  berubah, teks kosong hanya saat benar kosong).
- textScaler besar: minHeight/minimumSize bukan clip;
  label gabungan boleh panjang, visual ellipsis tetap.
- ErrorState liveRegion di permukaan lama lain: pengumuman
  status sekali saat muncul, action tetap node sendiri.

## Sisa final sesudah batch ini

Star label bukan kata kerja (butuh kunci l10n baru);
permukaan lain belum diaudit (phone_use_settings, mobile
connector, chat_view besar, project settings/adopt sheet,
workspace discovery); jurnal atomik TERAKHIR; APK ramping/
signing/tes HP; secure storage Dart.
