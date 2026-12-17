# Hermes Prime — Agents/Discover/Local sidebar seam + panel a11y

Spec ditulis sebelum coding (batch 18 Des 2026).

## Masalah
- Agents (BotsScreen), Fleet/Discover (FleetScreen), Local Hermes
  (NgLocalRuntimeScreen) baru bisa dicapai dari More/Settings, command
  palette, dan deeplink `hermes://open/...` (941051c5). Sidebar/drawer —
  navigasi utama NextGen — tidak punya ketiganya.
- Tile sidebar yang ada: InkWell + Icon + Text tanpa Semantics gabungan,
  label bisa terbaca terpisah dari aksi tap; tinggi tile tidak dijamin
  >= 48dp (WCAG 2.5.5 / Android).
- Panel clarify/approval (`_InputPanel`/`_ClarifyChoice`): pilihan clarify
  Semantics(button, selected) tanpa label eksplisit dan tanpa status
  checked (radio/checkbox), minHeight 44 (<48), ikon pan_tool dekoratif
  tidak di-exclude, judul panel bukan header/liveRegion sehingga screen
  reader tidak diumumkan saat agent menunggu jawaban/persetujuan
  (WCAG 4.1.3 status messages, 1.3.1 info & relationships, 4.1.2
  name/role/value).

## Scope batch ini
1. `NgDestination` + `agents`, `fleet`, `local`. Sidebar baris tile ketiga:
   Agents (`ng_more_bots`, pets), Fleet/Discover
   (`ng_release_more_gateway_fleet`, people), Local (`ng_local_title`,
   phone) hanya bila `LocalRuntimeController.isSupported`, dibungkus
   `ListenableBuilder` supaya muncul setelah controller selesai init
   (sama pola Settings). Slot kosong (Expanded spacer) bila local tidak
   didukung, supaya lebar tile konsisten; tidak ada tile mati/disabled.
2. `_go` di main_page: tiga destinasi baru mendelegasikan ke helper lama
   `_openAgents/_openFleet/_openLocal` (konstruksi layar persis
   More/Settings, gate isSupported di helper, navigation-only: tidak
   mengirim/mengeksekusi apa pun, remote execution tetap Off, kartu
   persetujuan tidak disentuh). Tidak ada l10n baru, tidak ada Rust baru
   (flag-only rule: tidak ada keputusan baru yang perlu flag; gate
   isSupported yang sudah ada dipakai ulang).
3. A11y tile sidebar (semua tile): `Semantics(button: true, label: label)`
   + `ExcludeSemantics` untuk ikon/teks visual, key
   `ng-sidebar-<destination>`, `ConstrainedBox(minHeight: 48)`.
4. A11y panel clarify/approval:
   - `_ClarifyChoice`: `Semantics(button: true, label: label,
     checked: selected, selected: selected)` + ExcludeSemantics isi
     visual, minHeight 48.
   - Judul panel: `Semantics(header: true, liveRegion: true, label:
     title)` dengan teks visual di-exclude; ikon pan_tool dekoratif
     di-exclude. Body/command tetap teks biasa yang bisa dibaca
     berurutan setelah judul.
   - Tombol approval/skip/answer/secret/saveLogin sudah Material button
     berlabel teks: tidak diubah perilakunya.

## Edge cases
- Local tidak didukung: tile Local absen, deeplink/palette tetap no-op
  (perilaku lama), `_go(local)` tetap aman lewat gate `_openLocal`.
- Label panjang/terjemahan: tile tetap ellipsis 1 baris seperti tile lama;
  label semantics memakai string penuh (tidak terpotong visual).
- Text scale besar: tile minHeight 48 tapi boleh tumbuh; pilihan clarify
  wrap seperti sebelumnya (tes lama clarify_option_wrap harus tetap hijau).
- Tap tile saat drawer terbuka: helper menutup drawer lalu push route
  (perilaku palette/deeplink yang sama); docked sidebar: closeDrawer no-op.
- Pilihan clarify multi vs single: checked mencerminkan `_picked`;
  semantics tap tetap InkWell onTap yang sama, tidak ada jalur kirim baru.

## Tes
- Perluas `test/nextgen_agents_fleet_local_routing_test.dart`: destinasi
  baru, tile + key + gate + ListenableBuilder, delegasi `_go`, semantics
  tile.
- Perluas `test/clarify_option_wrap_test.dart` (widget): semantics pilihan
  (label, button, checked berubah setelah tap), tinggi >= 48, judul
  header+liveRegion.
- `flutter analyze` file terkait + tes terkait lokal; CI GitHub bukti akhir.

## Di luar scope
Jurnal atomik (TERAKHIR), APK ramping/signing/tes HP, secure storage
(tetap Dart), migrasi Rust baru, slash `/fleet|/local` (berisiko menimpa
perintah gateway bernama sama — tidak dilakukan tanpa bukti katalog).
