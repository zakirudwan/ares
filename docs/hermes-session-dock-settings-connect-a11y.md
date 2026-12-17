# Hermes Prime — session_dock / settings / connect a11y (spec)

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
Graphify/konteks parent: d42d0b69 Kanban a11y ter-push, CI
hijau 4/4 per head_sha; kandidat belum diaudit dari spec
Kanban: session_dock, settings/connect, model sheet/wheel,
cron, capability pages. Batch ini ambil tiga pertama.
Pelajaran spec a11y sebelumnya (443/444 SemanticsHandle
dispose eksplisit, 446 deploy key + ProxyCommand push fork,
155 CI per head_sha bukan badge) dipakai apa adanya.

## Kenapa tiga permukaan ini

- `lib/nextgen/ui/session_dock.dart` 1.662 baris: kartu di
  atas composer (goal/subagents/tasks/Kanban) + control
  sheet. Belum kena audit; section row sudah button+expanded
  tapi labelnya cuma show/hide.
- `lib/nextgen/ui/settings_page.dart` 1.558 baris: gateway,
  saved gateways, appearance, notifikasi, local Hermes.
  Sebagian sudah bagus (accent selected+tooltip+48dp,
  SegmentedButton 48dp, NgSectionLabel header dari batch
  shared-widgets), sisanya bolong.
- `lib/nextgen/ui/connect_screen.dart` 1.790 baris: address,
  probe, sign-in, profile chooser, discovery, appearance
  sheet. Pintu masuk pertama aplikasi; error/status belum
  liveRegion, beberapa IconButton tanpa nama.

Shared yang ikut disentuh hanya bila cacatnya di shared:
`NgRow` (min-height + button/merge) dan `NgPill`
(expanded state) di `lib/nextgen/ui/widgets.dart`.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/connect/sign-in/switch baru:
  toggle section, stop subagent, manage, test connection,
  switch gateway, sign-in, probe, discovery persis jalur
  lama. Semantics onTap memanggil handler visual yang sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama
  yang dipakai: `close`, `loading`, `appearance_tour_back`,
  `show_passphrase`/`hide_passphrase`, `ng_copy`,
  `ng_copied`, `ng_running`, `status_done`,
  `task_status_pending`, `task_status_cancelled`,
  `ng_subagent_queued/running/done/failed/stopped`,
  `catalog_scan_passed`, `catalog_scan_failed`,
  `catalog_skipped`, `theme_palette_*`, `ng_in_use`,
  show/hide section lama, `ng_control_open`,
  `ng_subagent_stop`, `ng_use_a_different_gateway`.
- Nol Rust baru: tidak ada keputusan/gate baru; plan Rust
  session_dock/settings_page/connect_screen/widgets dipakai
  apa adanya. Komposisi label semantics = presentasi Dart,
  pola sama dengan label kartu Kanban batch lalu. Secure
  storage tetap Dart.

## Audit (sebelum batch)

Sudah ada: dock section button+expanded+show/hide label,
tooltip stop subagent + remove subgoal, SwitchListTile
berlabel (appearance/notifikasi/wheel/reopen), accent
settings selected+tooltip lokal+48dp, SegmentedButton
settings 48dp, NgSectionLabel header, NgPill tappable
button+48dp, NgPrimaryButton busy tetap berlabel, NgField
label di atas field, ChoiceChip selected bawaan, ListTile
notifikasi berlabel.

Celah session_dock:
1. Section row tinggi ~32dp (padding 7 + ikon 18) < 48dp
   (2.5.5); label semantics cuma "Show/Hide X" — label
   section + detail (goal title, step in hand, subagent
   goal) node teks lepas terpisah dari tombolnya (1.3.1);
   goal show=hide sama-sama `ng_control_open`. Dots
   subagent/Kanban color-only ikut semantics (1.4.1).
2. Todo row: status hanya ikon/spinner/strikethrough —
   pending/running/done/cancelled tidak terumumkan
   (1.4.1/4.1.2); spinner tanpa label.
3. Subagent row: status ikon-saja, goal/line/meta node
   lepas (1.3.1); stop `visualDensity: compact` ikon 18
   target <48dp (2.5.5), tooltip generik tidak menyebut
   subagent mana (4.1.2).
4. Manage TextButton compact padding horizontal 4, tinggi
   <48dp (2.5.5). Progress task/goal tanpa semanticsLabel
   (persen bawaan tanpa konteks).
5. Control sheet: judul + header section/contract/gates/
   subgoals bukan header semantics (1.3.1); error teks
   statis bukan liveRegion (4.1.3); spinner busy di tombol
   tanpa label; remove subgoal target tidak dijamin 48dp.

Celah settings:
6. Label Theme/Accent teks biasa bukan header (1.3.1).
7. Identitas gateway (label/URL/pill status) node lepas,
   ikon dns dekoratif ikut terbaca (1.3.1).
8. `_kv` key/value node lepas (1.3.1).
9. Stage hasil test connection: outcome ikon-saja
   (passed/failed/checking/skipped hilang, 1.4.1/4.1.2),
   label/detail/fix node lepas, update progresif selama
   check bukan liveRegion (4.1.3).
10. Saved gateways: gateway aktif hanya radio-checked ikon
    + pill "In use" — selected state tidak ada di semantics
    (4.1.2); baris satu-baris (Add a gateway) NgRow tinggi
    ~40dp <48dp (2.5.5) dan NgRow tappable tidak eksplisit
    button/merge (judul/subtitle/trailing node lepas).
11. Local background: `Switch` telanjang di samping teks —
    node switch tanpa label sama sekali (4.1.2); issue
    teks statis bukan liveRegion (4.1.3).
12. Heading danger sign-out + judul recent-notifications
    sheet bukan header; ikon outcome attempt dekoratif
    dobel dengan teks outcome; hint notifikasi-off muncul
    tanpa liveRegion.

Celah connect:
13. AppBar back/close IconButton tanpa tooltip (4.1.2).
14. Appearance sheet: judul + label Theme/Accent bukan
    header; SegmentedButton tanpa minimumSize 48 (beda
    dengan settings); tooltip accent `a.name` nama enum
    Inggris tidak lokal (settings sudah pakai
    `theme_palette_*`), target tidak dijamin 48dp.
15. Judul address/sign-in/profile/guide/discovery + judul
    item guide bukan header (1.3.1).
16. Pill toggle (Cloudflare/certificate/custom headers/
    deployment token): expanded state tidak terumumkan,
    tone success = color-only untuk "sudah dikonfigurasi"
    (1.4.1/4.1.2). Pill gateway di sign-in tidak memberi
    tahu tap = ganti gateway.
17. Visibility password/token IconButton tanpa tooltip
    (4.1.2). Error sign-in (2 view), problem custom
    headers, error/empty discovery: teks statis bukan
    liveRegion (4.1.3). Waiting-for-browser statis.
18. Probe card reachable/gagal + warning address publik:
    ikon dekoratif dobel, hasil probe bukan liveRegion
    (4.1.3), `_kv` key/value node lepas.
19. Profile chooser: label "Profile" bukan header/grup
    (1.3.1). Address guide: blok copy InkWell tanpa
    button role/label (4.1.2), tinggi tidak dijamin 48dp.
    Discovery spinner tanpa semanticsLabel; ikon check
    saved-token dekoratif dobel.

## Rencana batch

1. Shared `widgets.dart`:
   - `NgRow`: `ConstrainedBox(minHeight: 48)`; label
     eksplisit `judul [· subtitle]` pada
     `Semantics(button: onTap != null, selected: param baru
     opsional, onTap: onTap)` + ExcludeSemantics hanya
     ikon/judul/subtitle/chevron visual. Trailing TETAP
     node sendiri: audit call site menemukan trailing
     interaktif (Restore di more_page, fix di
     phone_use_settings) yang tidak boleh ditelan
     MergeSemantics. Non-tappable: label sama tanpa
     button. Param `semanticLabelSuffix` opsional untuk
     tambahan label (saved gateway aktif + in-use, subtitle
     URL tetap ikut).
   - `NgPill`: parameter `expanded` opsional diteruskan ke
     Semantics button-nya; display-only tidak berubah.
2. session_dock:
   - Section row: minHeight 48; satu node
     `Semantics(button, expanded, label: show/hide ·
     label [· detail], onTap: toggle)` +
     ExcludeSemantics visual (dots/ikon/teks tidak dobel).
   - Todo row: satu node label `status · content`
     (status dari kunci lama per NgTodoStatus) +
     ExcludeSemantics visual.
   - Subagent row: satu node label `goal · status · line
     · meta` + ExcludeSemantics visual; stop constraints
     48x48, tooltip `ng_subagent_stop · goal`.
   - Manage minimumSize 48 tinggi. Progress task/goal
     semanticsLabel konteks lama (tasks done/total, goal
     turns). Spinner busy tombol + add-subgoal
     semanticsLabel `loading`.
   - Control sheet: judul/header section/contract/gates/
     subgoals `Semantics(header: true)` (label case asli,
     visual uppercase di-exclude); error liveRegion;
     remove subgoal constraints 48x48.
3. settings:
   - Theme/Accent label header. Identitas gateway
     MergeSemantics + ikon ExcludeSemantics. `_kv`
     MergeSemantics.
   - Stage: satu node liveRegion label `stage · outcome ·
     detail [· fix]` + ExcludeSemantics visual; outcome
     dari kunci lama per CheckOutcome.
   - Saved gateways: NgRow `selected:` aktif true / lain
     false eksplisit; label aktif ditambah `ng_in_use`
     via semanticLabelSuffix dan pill visualnya di-exclude
     supaya tidak dobel. Add-gateway ikut 48dp shared.
   - Local background: Row+Switch dibungkus MergeSemantics
     (node switch membawa title+subtitle; SwitchListTile
     ditolak karena tes lama meng-cast key ke `Switch` dan
     layout berubah); issue liveRegion di bawah merge.
   - Danger heading + judul recent sheet header; ikon
     attempt ExcludeSemantics; hint notifikasi-off
     liveRegion.
4. connect:
   - Back tooltip `appearance_tour_back`, close tooltip
     `close`. Appearance sheet: header judul/Theme/Accent,
     SegmentedButton minimumSize 48, accent tooltip
     `theme_palette_*` + constraints 48 (samakan settings).
   - Header: judul address/sign-in/profile/guide/discovery
     + item guide + label profile chooser.
   - Pill toggle expanded state via NgPill baru; pill
     gateway sign-in hint `ng_use_a_different_gateway`.
   - Visibility tooltip show/hide_passphrase. liveRegion:
     error sign-in kedua view, problem custom headers,
     error+empty discovery, waiting-for-browser, probe
     card (reachable + gagal). Ikon dekoratif probe/
     warning/saved-token ExcludeSemantics. `_kv` merge.
   - Guide copy: Semantics button label `ng_copy ·
     hermes dashboard --host 0.0.0.0`, onTap handler lama,
     ExcludeSemantics visual, minHeight 48. Discovery
     spinner semanticsLabel `loading`.
5. Tes baru `test/session_dock_settings_connect_a11y_test.dart`:
   - Dock fixture pola nextgen_session_dock_test: section
     row satu node button expanded=false berlabel
     show+label+detail, rect >=48; tap semantics membuka,
     todo node `Done · …`/`Running · …`, subagent node
     berisi goal+status, stop rect >=48 bertooltip goal,
     Manage rect >=48.
   - NgRow/NgPill langsung: row tappable satu node button
     label judul+subtitle rect >=48, row non-tappable
     bukan button; pill expanded terumumkan.
   - Connect fixture pola profile-step (connManager+prefs,
     tanpa server): close bertooltip, judul header, pill
     Cloudflare expanded false→true sesudah tap, appearance
     sheet accent bertooltip lokal + rect >=48, segmented
     rect >=48.
   - Settings fixture pola tailnet-card (NgScope +
     NgSettingsPage): kategori connections → saved gateway
     aktif selected=true, baris lain button selected=false,
     Add a gateway rect >=48; kategori appearance → header
     Theme/Accent.
   - Yang tidak terjangkau fixture ringan (control sheet
     header/error, stage liveRegion, local background
     switch, sign-in visibility/error, probe/discovery/
     guide): dibuktikan analyze + pola identik batch
     sebelumnya, dicatat belum terbukti widget.
   - SemanticsHandle dispose eksplisit (443/444).
6. `flutter analyze` file terkait bersih; tes baru +
   regresi session_dock/profile_step/settings_tailnet/
   notification_layout terkait hijau lokal; self-review
   checklist kedua skill (reviewer independen tidak ada
   di depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
7. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis (446). CI commit baru
   diverifikasi per head_sha API; API unauth rate-limit =
   retry berjarak, badge bukan bukti (155).

## Edge cases

- Label section detail panjang ellipsis visual: label
  semantics utuh.
- textScaler 2-3x: minHeight/constraints bukan clip;
  layout test dock 1.6x lama jadi regresi.
- Subagent elapsed tick 1 detik: label berubah, bukan
  liveRegion, tidak spam screen reader.
- NgRow trailing interaktif ada (Restore more_page, fix
  phone_use): label eksplisit + exclude teks saja,
  trailing tetap node/aksi sendiri (sudah diaudit,
  rencana disesuaikan sebelum coding).
- Saved gateway aktif onTap null tetap null (tidak jadi
  button), selected saja yang ditambah.
- Pill expanded hanya untuk pill toggle; pill aksi biasa
  expanded null = tidak diumumkan.
- Probe liveRegion: card muncul sekali sesudah test,
  bukan per ketikan; warning address publik sengaja bukan
  liveRegion (muncul saat mengetik = spam).
- SwitchListTile local background: onChanged null saat
  busy persis mask lama; issue tetap teks terpisah.

## Sisa final sesudah batch ini

Wiring/a11y permukaan berikutnya hanya bila audit menemukan
(kandidat belum diaudit: model sheet/wheel, cron, capability
pages), tone-success pill connect "sudah dikonfigurasi"
masih color-only (butuh kunci l10n baru / ikon visual —
keputusan terpisah), jurnal atomik TERAKHIR, APK
ramping/signing/tes HP, secure storage tetap Dart.
