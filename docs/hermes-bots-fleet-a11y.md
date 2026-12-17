# Hermes Prime — Agents/Discover a11y audit: Bots + Fleet (spec)

Tanggal: 18 Des 2026. Skill: accessibility-testing (WCAG 2.1/2.2 mobile:
label/hint, reading order, dynamic type, contrast, touch target >=48dp,
status messages 4.1.3) + flutter-dart-code-review (Semantics/
MergeSemantics/ExcludeSemantics, semanticLabel, contrast >=4.5:1,
tappable >=48, warna bukan satu-satunya indikator, teks ikut skala sistem).
Graphify: 444 (Local a11y + fix CI 40dc, commit 66d6f6c7).

## Batasan tetap

- Remote execution tetap **Off**; batch ini navigation/display-only,
  nol jalur eksekusi baru, kartu persetujuan tidak disentuh.
- Jurnal atomik **TERAKHIR**, belum disentuh di batch ini.
- Tanpa squash. PNG dirty lama tidak disentuh.
- Nol l10n baru bila kunci lama cukup (`loading`, label tab/tile yang ada);
  secure storage tetap Dart.

## Audit (sebelum batch)

### Bots — `lib/core/screens/bots_screen.dart` (4239 baris)

- Kuat: 14/14 `IconButton` ber-`tooltip` l10n (nama aksesibel ada);
  tab `SegmentedButton` mode ikon-saja memakai `tooltip` = label tab;
  `ListTile`/`CheckboxListTile` membawa semantik bawaan.
- Celah:
  1. Hanya 1 `Semantics`, 0 `liveRegion`, 0 `header: true` — struktur
     judul/seksi tidak terbaca screen reader (WCAG 1.3.1/2.4.6).
  2. 7 `CircularProgressIndicator` + 1 `LinearProgressIndicator` tanpa
     `semanticsLabel` — status loading tidak diumumkan (4.1.3).
     Termasuk spinner di dalam tombol buat-room/tambah (tombol kehilangan
     nama saat busy, pola yang sama seperti NgPrimaryButton di 444).
  3. Layar gagal `_loadBody` (`ng_bots_unavailable` + sebab + Refresh)
     dan banner error bukan live region — kegagalan tidak diumumkan.
  4. Teks `fontSize: 12` + `HermesTokens.muted` (= `onSurfaceVariant`)
     di beberapa label seksi; kontras mengikuti token tema yang sudah
     diuji, tapi ukuran tetap harus ikut `textScaler` sistem (1.4.4) —
     verifikasi, jangan ubah token di batch ini.

### Fleet — `lib/core/screens/fleet_screen.dart` (708 baris)

- Kuat: 3/3 `IconButton` ber-`tooltip`; tile navigasi `ListTile`
  (button + judul + subjudul); status gateway ditulis sebagai teks di
  subjudul (`fleetGatewayStateLabel`), bukan warna saja (1.4.1);
  error lewat `SnackBar` (diumumkan platform).
- Celah:
  1. 0 `Semantics`, 0 `liveRegion`, 0 `header: true`.
  2. 2 `LinearProgressIndicator` (host loading, chat fleet) tanpa
     `semanticsLabel` (4.1.3).
  3. Judul grup gateway (label koneksi) bukan header; urutan baca
     tile -> grup belum punya penanda seksi (1.3.1).

### Discover — `lib/core/widgets/workspace_discovery_view.dart` (795 baris)

- Sudah ada 1 `liveRegion`; 2/2 `IconButton` ber-`tooltip`.
  Di luar batch ini kecuali regresi ditemukan.

## Rencana batch (spec dulu, tes, commit lokal)

1. Bots: `semanticsLabel: context.sharedL10n.loading` pada indikator
   loading layar penuh/tab; spinner-dalam-tombol diberi label tombolnya
   sendiri supaya nama tidak hilang saat busy.
2. Bots: bungkus judul+sebab layar gagal dan banner error dengan
   `Semantics(liveRegion: true, header: true)` pada judulnya saja
   (jangan gabung tombol Refresh ke live region).
3. Fleet: `semanticsLabel` loading pada 2 `LinearProgressIndicator`;
   judul grup gateway + tile koneksi belum-terpasang jadi
   `Semantics(header: true)`.
4. Tes widget baru `test/bots_fleet_a11y_test.dart`:
   - Bots loading: spinner berlabel `Loading` di frame pertama,
     lalu roster termuat, Refresh + tab Roster berlabel.
   - Fleet kosong: tile navigasi = button berlabel + tap action,
     tinggi >=48dp.
   - SemanticsHandle di-dispose eksplisit di akhir tes (pelajaran 443).
   - Bagian Bots yang butuh koneksi live tidak dipalsukan; yang tidak
     bisa dipump tanpa gateway dicatat sebagai belum terbukti, bukan
     diklaim lolos.
5. `flutter analyze` file terkait bersih; tes terkait lolos;
   self-review checklist kedua skill (reviewer independen tidak ada
   di depth 2/2 — kuota 15+15 tidak terpenuhi, jujur).

## Sisa final sesudah batch ini

Agents/Discover wiring lebih dalam, Bubbles/@-picker penuh,
jurnal atomik TERAKHIR, APK ramping/signing/tes HP.
