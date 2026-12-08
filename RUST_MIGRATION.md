# Migrasi Rust Ares (bertahap)

Basis: rusty4444/ares (Flutter/Dart). UI, state, dan network tetap Dart.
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

## Build APK

Workflow `.github/workflows/build-apk-rust.yml`: cargo test, analyze,
test redaksi Dart, `flutter build apk --release` arm64, verifikasi
`libares_rust.so` ada di dalam APK, upload artifact `ares-apk-rust`.
Tanpa keystore khusus APK memakai debug key: bisa dipasang di HP,
belum siap Play Store.

## Kandidat modul berikutnya

Parsing markdown/highlight, pencarian/filter sesi, proyeksi transkrip,
crypto/backup config, archive/preview dokumen, proses gambar, parsing
terminal. Satu per satu, masing-masing dengan test paritas dan bench
sebelum diaktifkan.
