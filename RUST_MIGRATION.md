# Migrasi Rust Hermes Prime (bertahap)

Basis: rusty4444/ares (Ares) (Flutter/Dart). UI, state, dan network tetap Dart.
Yang dipindah ke Rust hanya logika murni berat, satu modul sekali jalan,
dengan pola bukti fast-anything/rust-anything ditiru manual karena kedua
alat itu belum mendukung Dart/Flutter (fast-anything: Dart masih
"considering" di roadmap, scan Android hanya ranking; rust-anything
analyze hanya mengenali bagian Python repo ini).

## Modul pertama: redaksi transkrip

- Asli: `lib/core/history/transcript_redaction.dart` (`redactSecrets`),
  beberapa pass regex atas export sampai 2 MiB, sebelumnya jalan di
  isolate Dart terpisah untuk input > 64 KiB.
- Port: `rust/src/api/redaction.rs` (`redact_secrets_large`), aturan dan
  urutan sama persis, diakses lewat flutter_rust_bridge 2.13.0 +
  cargokit (`rust_builder/`).
- Wiring: `redactTranscript` memakai Rust untuk input besar; input kecil
  tetap Dart sinkron (biaya FFI tidak sebanding), dan bila library native
  gagal dimuat, fallback ke isolate Dart seperti sebelumnya.
- Paritas: unit test Rust meniru kasus test Dart; output Dart dan Rust
  sama pada kasus uji, termasuk perilaku query-param yang sama.
- Ukuran di VM pengembangan (1,5 CPU): Dart 2242 ms vs Rust 966 ms untuk
  export 2 MiB yang sama (~2,3x), tanpa spawn isolate.

## Modul kedua: sanitasi gambar lampiran

- Asli: `AttachmentDraftService.prepareImage` men-decode JPEG/PNG/WebP,
  membetulkan orientasi EXIF, menghapus metadata, lalu encode ulang
  (JPEG quality 85; PNG/WebP menjadi PNG) secara sinkron di isolate
  pemanggil, tanpa batas piksel selain default decoder 268 MP.
- Port: `rust/src/api/image.rs` (`sanitize_attachment_image`, crate
  `image` fitur jpeg/png/webp saja) untuk gambar diam >= 256 KiB.
  Gambar animasi PNG/WebP tetap Dart karena decoder Dart mempertahankannya
  sebagai APNG; kegagalan Rust/library native fallback ke Dart di isolate
  terpisah. Input <= 64 KiB tetap inline.
- Batas baru kedua jalur: maks 50 MP, maks 32768 px per sisi, dicek dari
  header sebelum alokasi piksel (anti decompression bomb).
- Bench sintetis 3000x2000 di VM 1,5 CPU, kualitas setara, median 3:
  JPEG Dart isolate 883 ms vs Rust 334 ms; PNG 530 vs 329 ms;
  WebP->PNG 1990 vs 1604 ms. Binary bench Rust host ~1,0 MB; baseline
  artifact APK sebelum modul ini 76 MB (run 47979976154).

## Build APK dan Release

Workflow `.github/workflows/build-apk-rust.yml`: cargo test, analyze,
test Dart, `flutter build apk --release` arm64 (target Rust arm64 saja),
verifikasi `libares_rust.so` ada di dalam APK, upload artifact
`ares-apk-rust`. Tanpa keystore khusus APK memakai debug key: bisa
dipasang di HP, belum siap Play Store.

Push tag `v*-rust.*` (mis. `v1.0.0-rust.1`) menjalankan
`.github/workflows/release-apk-rust.yml`: build yang sama lalu publish
`ares-<tag>-arm64.apk` ke GitHub Release fork ini.

## Kandidat modul berikutnya

Decode + slimming history, preview dokumen Office, sanitasi teks speech
incremental. Parsing markdown/highlight, pencarian sesi, crypto/backup,
dan terminal dinilai tidak layak dipindah (sudah di isolate/FTS5,
input kecil/langka, atau terikat UI/state). Satu per satu, masing-masing
dengan test paritas dan bench sebelum diaktifkan.
