# Hermes Prime — Agents/Discover wiring dalam: header seksi Bots + dynamic type (spec)

Tanggal: 18 Des 2026. Spec ditulis sebelum coding.
Skill: accessibility-testing penuh (WCAG 2.1/2.2 mobile: label/hint,
reading order/header 1.3.1+2.4.6, dynamic type 1.4.4 resize 200% +
1.4.10 reflow, contrast 1.4.3, touch target >=48dp 2.5.5, status
messages 4.1.3, name/role/value 4.1.2, color-only 1.4.1) +
flutter-dart-code-review penuh (Semantics/MergeSemantics/
ExcludeSemantics, semanticLabel, contrast >=4.5:1, tappable >=48,
teks ikut skala sistem, const, no logic in build, l10n accessor,
mounted/context-after-await, test widget perilaku).
Graphify: 446 dibaca (push 66d6f6c7 CI hijau 4/4; 44bcb1ac Bots/Fleet
a11y ter-push main+rust-transcript-redaction; CI 44bcb1ac saat itu
Native success, PR Quality + Build APK in_progress, API unauth
rate-limit — verifikasi final per head_sha wajib diulang batch ini).

## Batasan tetap

- Remote execution tetap **Off**; batch navigation/display-only,
  nol jalur eksekusi/kirim baru, kartu persetujuan tidak disentuh.
- Jurnal atomik **TERAKHIR**, tidak disentuh batch ini.
- Tanpa squash. 2 PNG dirty lama
  (`docs/generation-speed-images/fixture-{dark,light}.png`) tidak
  disentuh, tidak di-stage.
- Nol l10n baru (kunci lama cukup: `loading`, `ng_bots_section_toggle`,
  judul yang sudah ada) — pelajaran CI l10n: kunci baru wajib 14 locale.
- Nol Rust baru: tidak ada keputusan/gate baru; gate lama
  (searching/collapsed/bs2) dipakai apa adanya. Secure storage Dart.

## Audit (sebelum batch)

### Bots — header seksi roster (`_sectionHeader`, bots_screen.dart)

Sudah ada (44bcb1ac): `Semantics(button, expanded, label: toggle(name))`
+ InkWell onTap collapse; menu opsi ber-tooltip.
Celah tersisa:
1. Bukan `header: true` — screen reader tidak bisa lompat antar seksi
   (1.3.1/2.4.6), padahal ini judul seksi roster.
2. Isi visual (ikon chevron, nama, hitungan) tidak di-ExcludeSemantics:
   nama+angka terbaca lagi sebagai node lepas sesudah label toggle
   (duplikasi reading order), ikon dekoratif ikut pohon.
3. Hitungan bot per seksi hanya visual, tidak ada di label semantics.
4. Saat searching: `onTap: null` (seksi dipaksa terbuka) tapi Semantics
   tetap button tanpa `enabled: false` — menjanjikan aksi yang tidak ada
   (4.1.2 name/role/value tidak jujur).
5. Tinggi tap target: padding vertikal 4 + ikon 24/titleSmall; seksi
   ber-menu tertolong PopupMenuButton 48dp, tapi **Unassigned tanpa
   menu hanya ~32dp** < 48dp (2.5.5).

### Bots — judul lain + dynamic type

- Judul scope Routines (`titleSmall`, maxLines 2 ellipsis), judul kartu
  install/thumbnail (w600): bukan header semantics (1.3.1).
- 5 teks `fontSize: 12` (+ muted = onSurfaceVariant): di Flutter
  TextStyle fontSize tetap ikut `textScaler` sistem secara default,
  jadi 1.4.4 terpenuhi **asal** tidak ada yang mematikan scaler dan
  layout tidak overflow/clip di skala besar. Belum pernah dibuktikan
  tes: banner error (Row), baris search roster, header seksi
  (nama maxLines 2 ellipsis — label semantics harus tetap utuh),
  catatan kaki fontSize 12 di ListView.
- Kontras muted/onErrorContainer mengikuti token tema yang sudah ada;
  batch ini tidak mengubah token/warna (verifikasi saja, catat).

### Discover — `workspace_discovery_view.dart`

- `LinearProgressIndicator` busy **tanpa** `semanticsLabel`
  (terlewat di 44bcb1ac; 4.1.3/4.1.2).
- Judul seksi `titleMedium` ("Gateway scan policy",
  "Repositories shown …") bukan header (1.3.1).
- Kuat: failure liveRegion, 2/2 IconButton ber-tooltip, ListTile repo
  title+subtitle tergabung, ExpansionTile bawaan ber-semantics.

### Fleet — `fleet_screen.dart`

- Header grup gateway sudah `header: true` (44bcb1ac), tile navigasi
  ListTile button >=48 (tes 44bcb1ac). Tidak ada celah baru yang
  ditemukan di audit batch ini; hanya regresi yang dijaga.

## Rencana batch

1. Bots `_sectionHeader`: `Semantics(header: true, button: true,
   expanded: !collapsed, enabled: !searching, label: '<toggle(name)>,
   <count>')` — count angka polos sesudah koma (tanpa l10n baru;
   angka dibaca screen reader dalam bahasa pengguna). Visual
   ikon/nama/count di-ExcludeSemantics; PopupMenuButton tetap di luar
   exclude (aksi sendiri, tooltip utuh). `ConstrainedBox(minHeight: 48)`
   pada InkWell supaya Unassigned >=48dp dan boleh tumbuh saat
   textScaler besar (nama maxLines 2 tetap).
2. Bots judul Routines scope + install + thumbnail:
   `Semantics(header: true, child: Text(...))` (pola Fleet 44bcb1ac).
3. Discover: `LinearProgressIndicator(semanticsLabel: loading)`;
   dua judul titleMedium jadi header semantics pola sama.
4. Tes widget perluas `test/bots_fleet_a11y_test.dart`:
   - Seksi roster (fixture sections: sec-a Clients + Unassigned):
     node header+button+expanded, label berisi nama+count, tinggi
     >=48 untuk Unassigned juga, menu opsi tetap berlabel terpisah;
     tap header collapse -> expanded false (perilaku lama utuh).
   - Dynamic type: pump Bots roster textScaler 2.0 (dan Fleet kosong
     2.0) di viewport sempit 400dp: tidak ada overflow exception,
     teks catatan fontSize 12 ter-render lebih tinggi dari skala 1.0
     (bukti ikut scaler, bukan terkunci), header seksi tetap >=48.
   - SemanticsHandle dispose eksplisit (pelajaran 443/444).
   - Yang butuh gateway live (install/thumbnail/routines header,
     Discover busy) tidak dipalsukan: dibuktikan analyze + pola
     identik header Fleet yang sudah ter-tes; dicatat belum terbukti
     widget bila fixture tidak menjangkau.
5. `flutter analyze` file terkait bersih; tes a11y + regresi
   bots_sections/bots_screen/fleet_navigation/workspace_discovery
   terkait hijau lokal; self-review checklist kedua skill
   (reviewer independen tidak ada di depth 2/2 — kuota 15+15
   tidak terpenuhi, jujur).
6. Push fork main + rust-transcript-redaction, ls-remote verifikasi
   sama persis (deploy key + ProxyCommand pelajaran 446).
   CI commit baru + CI 44bcb1ac diverifikasi per head_sha API;
   API unauth rate-limit = retry berjarak, badge bukan bukti (155).

## Edge cases

- Searching: header tetap header, button disabled (enabled false),
  expanded true; tap visual tetap no-op seperti lama.
- Nama seksi panjang + textScaler 2-3x: visual ellipsis maxLines 2,
  label semantics nama utuh; minHeight 48 boleh tumbuh, bukan clip.
- Count 0 (seksi kosong): label tetap menyebut 0.
- ExcludeSemantics tidak menghapus widget: find.text tes lama aman.
- Menu di dalam InkWell header: tap menu tidak ikut collapse
  (perilaku lama, dijaga tes sections yang ada).

## Sisa final sesudah batch ini

Bubbles/@-picker penuh, Agents/Discover wiring sisa (bila audit
berikutnya menemukan), jurnal atomik TERAKHIR, APK ramping/signing/
tes HP, secure storage tetap Dart.
