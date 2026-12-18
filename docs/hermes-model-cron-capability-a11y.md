# Hermes Prime — model sheet/wheel/choice, cron, capability a11y (spec)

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
Graphify/konteks parent: 00b90bee di atas f76d10e3
(session_dock/settings/connect a11y), CI hijau 4/4 per
head_sha; sisa kandidat belum diaudit dari spec lalu: model
sheet/wheel, cron, capability pages. Batch ini ambil ketiganya.
Pelajaran graphify batch lalu dipakai: MergeSemantics di luar
Semantics(selected) supaya state nempel ke node tombol,
SemanticsHandle dispose eksplisit, analyze penuh
--fatal-infos sebelum push (shard0 PR Quality), push fork via
deploy key + ProxyCommand, CI per head_sha bukan badge.

## Permukaan

- `lib/nextgen/ui/model_sheet.dart` (919 baris, classic list)
  + part `model_wheel_sheet.dart` (1.601 baris, wheel +
  thinking slider) + `model_choice_sheet.dart` (518 baris,
  daftar harga/capability untuk Models page).
- `lib/nextgen/ui/scheduled_page.dart` (695 baris, cron:
  daftar job, detail job + runs, sheet job baru). CronScreen
  core lama tidak terjangkau dari nextgen (nol call site di
  lib selain definisinya) — di luar batch.
- `lib/core/capabilities/capability_pages.dart` (2.650 baris:
  CapabilityAdminScreen 4 tab Skills/Plugins/Connectors/
  Backends + BrowserVaultScreen + AgentPolicyScreen), dibuka
  dari `NgCapabilitiesPage`. `capability_admin.dart` nol UI.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/switch/toggle/install baru:
  pick model, star, filter, effort, wheel tap/drag, slider,
  run/pause/delete/create job, toggle skill/plugin/connector,
  install/update/remove/probe persis jalur lama. Semantics
  onTap memanggil handler visual yang sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  `loading`, `ng_starred`, `ng_model`, `ng_models`,
  `ng_active`, `ng_paused`, `ng_next`, `ng_last`,
  `ng_last_2`, `ng_delete`, `ng_thinking_2`, tooltip
  capability lama + nama item, `backButtonTooltip` Material.
  Star tidak punya kunci aksi khusus; label memakai
  `ng_starred · <model>` + selected state (jujur: bukan
  kata kerja, dicatat sisa).
- Nol Rust baru: plan Rust model_sheet/model_wheel/
  model_choice_sheet/scheduled_page/capability_pages dipakai
  apa adanya. Komposisi label semantics = presentasi Dart,
  pola batch sebelumnya. Secure storage tetap Dart.

## Audit (sebelum batch)

Sudah ada: wheel item button+selected+label (72x64/80x60),
thinking slider Semantics slider+value+increase/decrease,
ChoiceChip selected bawaan, NgSectionLabel header, NgRow
button+48dp, NgPill teks, capability TabBar/ListTile/
SwitchListTile/CheckboxListTile berlabel, IconButton
capability bertooltip (generik), delete job bertooltip,
FAB berlabel.

Celah model sheet classic + choice:
1. Judul sheet teks biasa bukan header (1.3.1).
2. Tile model: current hanya ikon check_circle + warna —
   selected state tidak ada di semantics (1.4.1/4.1.2);
   ikon leading ikut semantics; dense tile tidak dijamin
   48dp (2.5.5). Sama tile default choice.
3. Star IconButton tanpa tooltip sama sekali, target tidak
   dijamin 48dp, starred state ikon/warna saja (4.1.2).
4. Baris chip effort/provider tinggi 40/44dp <48dp (2.5.5).
5. Error/empty/no-match teks statis bukan liveRegion
   (4.1.3); spinner loading tanpa semanticsLabel.
6. Search hintText sudah jadi label field bawaan Flutter —
   dibiarkan, bukan celah.

Celah wheel:
7. Header provider + jumlah model node teks lepas, bukan
   header/grup (1.3.1).
8. Back/close GestureDetector + Tooltip saja: tidak ada
   button role/label di semantics tree (4.1.2) walau target
   48x48.
9. Item wheel: label model tanpa provider (mode models)
   dan provider tanpa jumlah model (mode providers);
   logo provider di dalam item punya node image sendiri
   dobel dengan label tombol (1.3.1). Hub tengah
   IgnorePointer tapi teks+logo tetap node semantics dobel
   dengan item fokus.
10. Kartu model aktif (pill provider+model): logo node
    image + teks model node lepas (1.3.1).
11. Thinking slider: Semantics slider tanpa label; teks
    Thinking/level/Off/Ultra node lepas dobel dengan value
    slider (1.3.1/4.1.2). Target keseluruhan kolom >48dp
    (label+track 36+label) — bukan celah target.
12. Loading spinner tanpa label; error/empty bukan
    liveRegion (4.1.3); Retry TextButton tinggi bawaan
    <48dp (2.5.5).

Celah cron (scheduled):
13. Kartu job NgCard onTap InkWell tanpa button role;
    nama/status pill/jadwal/next/last node lepas (1.3.1/
    4.1.2). Status aktif/paused sudah teks pill — tinggal
    digabung ke node kartu.
14. Loading spinner tanpa label; error NgEmpty bukan
    liveRegion (4.1.3).
15. Detail job: jadwal/next/delivers node lepas (1.3.1);
    delete tooltip generik tidak menyebut job mana
    (4.1.2); runs spinner tanpa label.
16. Sheet job baru: judul bukan header; error validasi/
    simpan teks statis bukan liveRegion (4.1.3).

Celah capability:
17. Switch telanjang di trailing ListTile (skills,
    plugins, connectors): node switch tanpa label item
    (4.1.2) — pola sama local-background batch lalu.
18. IconButton tooltip generik (lock/edit/archive/update/
    remove/probe/logs/remove-account/vault) tidak menyebut
    item mana (4.1.2).
19. Error/notice semua tab + vault + policy teks statis
    bukan liveRegion (4.1.3); LinearProgressIndicator
    skills tanpa semanticsLabel.
20. Backends: provider/backend aktif hanya teks "Active"
    di trailing, selected state tidak ada (4.1.2); judul
    grup backends-for/terminal-backends teks biasa bukan
    header (1.3.1).

## Rencana batch

1. model_sheet classic: judul Semantics(header); tile
   `selected: current`, `minTileHeight: 48`, leading
   ExcludeSemantics; star MergeSemantics >
   Semantics(selected: isStarred) > IconButton tooltip
   `ng_starred · model`, constraints 48x48; chip row
   40/44 -> 48; error/empty/no-match Semantics(liveRegion)
   ; spinner semanticsLabel `loading`.
2. model_choice_sheet: sama — judul header, tile +
   default tile selected + minTileHeight 48 + leading
   exclude, chip row 48, empty/no-match liveRegion.
3. wheel: header satu node header label
   `provider · N MODELS` (ExcludeSemantics visual);
   back Semantics(button, label backButtonTooltip,
   onTap handler lama) + ExcludeSemantics ikon; item
   label model `model · provider`, provider
   `provider · N MODELS`, child visual ExcludeSemantics;
   hub ExcludeSemantics; kartu model aktif
   MergeSemantics + logo ExcludeSemantics; slider
   label `ng_thinking_2` + visual ExcludeSemantics;
   spinner label loading, error/empty liveRegion, Retry
   minimumSize tinggi 48.
4. scheduled: kartu job Semantics(button, label
   `nama · aktif/paused · jadwal · next/last`, onTap
   handler lama) + ExcludeSemantics isi kartu; spinner
   label loading; error NgEmpty liveRegion label
   judul+body; detail MergeSemantics jadwal/next/
   delivers, delete tooltip `ng_delete · nama job`,
   runs spinner label loading; sheet baru judul header,
   error liveRegion.
5. capability_pages: helper kecil `_capSwitch(label,
   switch)` = MergeSemantics > Semantics(label) > Switch
   (key/value/onChanged persis); tooltip IconButton
   ditambah ` · nama item`; error/notice dibungkus
   Semantics(liveRegion: true) dengan key tetap di Text;
   LinearProgress semanticsLabel loading; ListTile
   provider/backend `selected: active`; judul grup
   backends Semantics(header).
6. Tes baru `test/model_cron_capability_a11y_test.dart`:
   - Choice sheet fixture katalog langsung: judul header,
     tile current selected=true, tile lain button
     selected=false, rect >=48, chip effort rect >=48.
   - Scheduled fixture MockClient cron/jobs: kartu job
     satu node button berlabel nama+Active+jadwal,
     rect >=48.
   - Capability fixture CapabilityAdmin rest fake skills:
     switch berlabel nama skill + toggled, tooltip
     lock/edit menyebut nama skill.
   - Yang tidak terjangkau fixture ringan (classic sheet
     + wheel penuh butuh chat controller + inventory,
     detail job, sheet baru, tab capability lain):
     dibuktikan analyze + pola identik batch sebelumnya
     + tes lama wheel/cron/capability regresi, dicatat
     belum terbukti widget.
   - SemanticsHandle dispose eksplisit (pelajaran lalu).
7. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal;
   self-review checklist kedua skill (reviewer independen
   tidak ada di depth 2/2 — kuota 15+15 tidak terpenuhi,
   jujur).
8. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis. CI commit baru diverifikasi per
   head_sha API; badge bukan bukti.

## Edge cases

- Label model/provider panjang ellipsis visual: label
  semantics utuh.
- textScaler besar: minTileHeight/constraints bukan clip;
  chip row 48 menampung teks chip.
- Wheel item di luar visibleRange tidak dibangun — node
  semantics hanya item terlihat, sama seperti visual;
  drag tetap jalur visual, tap semantics = _tapItem sama.
- Slider increase/decrease di ujung tetap null (mask Rust
  lama), label tidak mengubah mask.
- Kartu job paused: label tanpa next (sama visual),
  status Paused ikut label.
- Switch capability onChanged null/busy persis mask lama;
  MergeSemantics tidak mengganti widget/key (tes lama
  meng-cast key ke Switch).
- Error liveRegion: muncul sekali sesudah aksi/load,
  bukan per ketikan.

## Sisa final sesudah batch ini

Star label bukan kata kerja (butuh kunci l10n baru —
keputusan terpisah), tone-success pill connect masih
color-only (batch lalu), jurnal atomik TERAKHIR, APK
ramping/signing/tes HP, secure storage tetap Dart.
