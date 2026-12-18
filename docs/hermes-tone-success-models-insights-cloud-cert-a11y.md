# Hermes Prime — tone-success pill + models/insights/cloud/cert a11y (spec)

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
Graphify/konteks parent: 8d3a0e17 (model sheet/wheel/choice +
cron + capability a11y), CI hijau 4/4 per head_sha; sisa dari
spec lalu: tone-success pill connect "sudah dikonfigurasi"
masih color-only. Batch ini ambil itu + permukaan berikutnya
yang belum diaudit: models_page (nol Semantics), insights_page
(nol Semantics, satu-satunya pemakai NgSegmented),
cloud_providers_page + certificate_picker (nol Semantics).
Pelajaran graphify dipakai: Tooltip saja tidak memberi button
role; IgnorePointer tidak meng-exclude semantics; label
semantics berubah = update ekspektasi tes lama yang mengunci
label; SemanticsHandle dispose eksplisit; analyze penuh
--fatal-infos sebelum push (shard0 PR Quality); push fork via
deploy key + ProxyCommand; CI per head_sha bukan badge.

## Batasan tetap

- Remote execution tetap **Off**; batch display/semantics-
  only. Nol jalur eksekusi/kirim/switch/toggle baru: pill
  toggle panel, ganti model aux/fallback, browse provider,
  segmented hari, edit key, pick/clear cert, retry persis
  jalur lama. Semantics onTap memanggil handler visual sama.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`)
  tidak disentuh, tidak di-stage.
- Nol l10n baru (kunci baru wajib 14 locale). Kunci lama:
  `ng_ready` ("Ready") sebagai suffix status pill success,
  `loading`, `show_passphrase`/`hide_passphrase` (pola connect
  sign-in), `ng_continue` untuk submit password cert,
  `ng_models_change`/`fallback_move_up`/`fallback_move_down`/
  `ng_remove` + nama model, pill teks lama (saved/not set,
  in use, rate limited, uses default).
- Nol Rust baru: plan Rust connect/models/insights/cloud/cert
  dipakai apa adanya. Komposisi label semantics = presentasi
  Dart, pola batch sebelumnya. Secure storage tetap Dart.

## Audit (sebelum batch)

Sudah ada: NgRow button+label+48dp, NgSectionLabel header,
NgPill tappable button+expanded+48dp, connect sign-in
visibility tooltip show/hide + error/waiting liveRegion,
models refresh tooltip, fallback up/down/remove tooltip
(generik), cloud refresh tooltip + NgRow, cert field label.

Celah tone-success pill (connect):
1. Pill "Need a client certificate?" + "Custom headers":
   terkonfigurasi hanya tone hijau (success vs neutral),
   label + ikon sama persis — color-only (1.4.1) dan state
   tidak ada di semantics (4.1.2). Expanded sudah diumumkan,
   configured belum.

Celah models_page:
2. Baris aux (helper task) InkWell tanpa button role/label
   gabungan; judul/hint/pill/detail node lepas, chevron ikon
   ikut semantics (1.3.1/4.1.2).
3. Fallback change: Tooltip + InkWell saja (tooltip tidak
   memberi button role), padding vertikal 4dp target <48dp
   (2.5.5); up/down/remove IconButton compact target <48dp,
   tooltip generik tidak menyebut model mana (4.1.2); nomor
   urut + locked note node lepas.
4. Baris provider InkWell tanpa button role/label gabungan;
   nama/jumlah/pill in-use/rate-limited/reset/warning/usage/
   akun node lepas, chevron ikut semantics (1.3.1/4.1.2).
5. Usage bar: label/persen/reset node lepas, bar warna saja
   tanpa nilai semantics (1.1.1/1.4.1).
6. Loading spinner tanpa semanticsLabel; unavailable
   (error+retry) teks statis bukan liveRegion (4.1.3),
   retry OutlinedButton tinggi bawaan <48dp (2.5.5).
   LinearProgressIndicator atas tanpa label.

Celah insights + NgSegmented:
7. NgSegmented GestureDetector telanjang: tidak ada button
   role/selected di semantics tree, selected hanya warna
   thumb/teks (1.4.1/4.1.2), tinggi ~36dp <48dp (2.5.5).
8. Error NgEmpty bukan liveRegion (4.1.3) — tapi ada action
   button di dalamnya, tidak boleh ExcludeSemantics utuh.
   Loading spinner tanpa label (teks di bawahnya node lepas).
9. Stat card label+value node lepas (1.3.1); rank row
   nama+value node lepas, bar tanpa nilai (1.1.1); daily
   chart bar Tooltip saja, tidak ada node semantics per hari
   (1.1.1).

Celah cloud_providers + certificate_picker:
10. Visibility toggle key dialog IconButton tanpa tooltip
    (4.1.2) — connect sign-in sudah punya pola show/hide.
11. NgRow key: pill saved/not-set node lepas dari label row
    (1.3.1); unavailable teks bukan liveRegion, retry
    TextButton <48dp; loading spinner tanpa label.
12. Cert card: submit password arrow IconButton tanpa
    tooltip (4.1.2); error + waitingFor teks statis bukan
    liveRegion (4.1.3); config terpasang ikon verified +
    label node lepas, ikon ikut semantics (1.3.1).

## Rencana batch

1. widgets NgPill: param `semanticLabelSuffix` (pola NgRow);
   label tappable = `text · suffix`; display-only dengan
   suffix dibungkus Semantics(label sama) + ExcludeSemantics
   visual. Connect: dua pill success saat terkonfigurasi
   ikon ganti `check_circle_outline` (isyarat visual non-
   warna) + suffix `ng_ready`; belum terkonfigurasi ikon +
   label lama persis.
2. widgets NgSegmented: tiap segmen Semantics(button,
   selected, label labelOf, onTap onChanged sama) +
   ExcludeSemantics teks; ConstrainedBox minHeight 48.
   NgEmpty: param `liveRegion` — judul+body jadi satu node
   liveRegion berlabel `title · body`, ikon ExcludeSemantics,
   action tetap node sendiri.
3. models_page: aux row Semantics(button bila tappable,
   label `label · hint? · model/uses-default · detail? ·
   effort?`, onTap handler lama) + ExcludeSemantics isi;
   fallback change Semantics(button, label
   `ng_models_change · model · detail`, onTap sama) +
   ExcludeSemantics isi + minHeight 48, up/down/remove
   constraints 48x48 + tooltip `aksi · model`; provider row
   Semantics(button bila onTap, label nama·jumlah·pill·
   reset/warning ringkas) + ExcludeSemantics header row,
   usage/akun tetap node sendiri di bawah (bukan ditelan);
   usage bar satu node label `window · persen · reset?` +
   ExcludeSemantics visual; _Loading spinner semanticsLabel
   `loading`; _Unavailable liveRegion label teks + retry
   minimumSize tinggi 48; progress atas semanticsLabel
   `loading`.
4. insights: error NgEmpty liveRegion; loading spinner
   semanticsLabel `loading` + teks ExcludeSemantics (satu
   node); stat MergeSemantics label·value; rank row satu
   node `nama · value` + ExcludeSemantics visual; daily bar
   Semantics(label tooltip lama) + ExcludeSemantics container,
   Tooltip visual tetap.
5. cloud: visibility tooltip show/hide passphrase; NgRow
   key semanticLabelSuffix saved/not-set + pill
   ExcludeSemantics; unavailable liveRegion + retry
   minimumSize 48; spinner semanticsLabel `loading`.
   Cert: submit tooltip `ng_continue`; error + waitingFor
   Semantics(liveRegion); config row MergeSemantics +
   ikon ExcludeSemantics (Remove tetap aksi sendiri di luar
   merge label — pola NgRow trailing).
6. Tes baru `test/tone_success_models_insights_a11y_test.dart`:
   - NgPill success suffix: node button label
     `Custom headers · Ready` + expanded; tanpa suffix label
     lama persis; NgSegmented: node button selected=true/false
     + rect >=48; NgEmpty liveRegion: node live berlabel
     judul·body + action button tetap ada.
   - Models fixture (support/models_page_fixture): aux row
     satu node button berlabel task+model, provider row satu
     node button nama+jumlah, fallback change button +
     tooltip up menyebut model + rect tombol >=48.
   - Yang tidak terjangkau fixture ringan (connect pill
     terkonfigurasi butuh status gateway, insights butuh
     scope gateway, cloud/cert dialog): dibuktikan analyze +
     pola identik batch sebelumnya + tes regresi terkait,
     dicatat belum terbukti widget.
   - SemanticsHandle dispose eksplisit (pelajaran lalu).
7. `flutter analyze --fatal-infos` penuh bersih sebelum
   push; tes baru + regresi terkait hijau lokal; self-review
   checklist kedua skill (reviewer independen tidak ada di
   depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).
8. Push fork main + rust-transcript-redaction, ls-remote
   verifikasi sama persis. CI commit baru diverifikasi per
   head_sha API; badge bukan bukti.

## Edge cases

- Pill success tapi panel terbuka: expanded + suffix Ready
  dua-duanya diumumkan, tidak saling menelan.
- Aux endpoint/custom: label pakai model + custom-endpoint
  detail sama seperti visual; aux tanpa model: label tanpa
  pill kosong.
- Provider onTap null (tidak bisa browse): bukan button,
  label tetap satu node; usage/akun di bawah tetap terbaca
  terpisah, tidak dobel dengan label header.
- Fallback locked: onChange null = teks biasa tetap, note
  locked tetap node sendiri; up di baris pertama onUp null
  = tombol disabled tetap berlabel.
- textScaler besar: minHeight/constraints bukan clip.
- LiveRegion error: muncul sekali sesudah load/aksi, bukan
  per ketikan; errorText field cloud tetap bawaan Flutter.

## Sisa final sesudah batch ini

Star label bukan kata kerja (butuh kunci l10n baru);
permukaan lain belum diaudit (more_page header/status,
main_page nav, projects, phone_use_settings, mobile
connector, chat_view besar, sessions_sidebar); jurnal atomik
TERAKHIR; APK ramping/signing/tes HP; secure storage Dart.
