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

## Modul ketiga: history decode + slimming (Rust)

Body history >= 128 KiB didecode + di-slimming Rust
(`rust/src/api/history.rs`, serde_json preserve_order): cap teks, preview
argumen tool call, dan key yang dibuang sama persis Dart
(`ngDecodeHistorySync`). Hasil balik sebagai satu string JSON ringkas,
jadi Dart cuma decode hasil slim, bukan deep-copy `List<Map>` dari
isolate. Kegagalan Rust/library native fallback ke Dart isolate.
Bench sintetis 60 row / body 4,1 MB di VM 1,5 CPU: Dart decode+slim
median 32 ms; Rust decode+slim+serialize 11 ms + Dart decode JSON slim
(986 KB) 7 ms. Output slim Rust dan Dart identik pada bench itu.

## Sanitasi speech incremental (Dart, bukan Rust)

`IncrementalSpeechSanitizer` di `lib/core/utils/speech_text.dart`:
kalimat selesai disanitasi sekali lalu di-cache, update streaming hanya
menyentuh tail yang belum selesai. Batas kalimat hanya dipercaya bila
segmennya seimbang backtick/bracket dan tanpa pipa tabel. Bench reply
24,6k karakter, update tiap 40 karakter: sanitize penuh berulang
median 9.491 ms kumulatif vs incremental ~115 ms. Paritas lawan
`sanitizeTextForSpeech` diuji per langkah streaming.

## Preview dokumen Office: tetap Dart isolate

Parser DOCX/XLSX/PPTX (`attachment_document_service.dart`) sudah jalan
di `compute` isolate dengan batas ketat (25 MiB compressed, 16 MiB
inflated, 200k event XML, teks 64k, DTD/entity ditolak, validasi ZIP
penuh sebelum inflate). Bench sintetis VM: DOCX 8.000 paragraf median
26 ms, XLSX 3.000 row x 8 cell 65 ms, PPTX 200 slide ~24 ms. Prototipe
Rust sederhana (zip + quick-xml, tanpa paritas keamanan) memang lebih
cepat, tapi port penuh parser keamanan 1.096 baris itu berisiko paritas
dan nambah ukuran APK demi puluhan ms di isolate. Tidak dipindah.

## Kandidat modul berikutnya

Parsing markdown/highlight, pencarian sesi, crypto/backup, dan terminal
dinilai tidak layak dipindah (sudah di isolate/FTS5, input kecil/langka,
atau terikat UI/state).

## Modul keempat: parser stream SSE + sanitasi speech (Rust)

Mengikuti urutan inti headless: parser stream dulu, lalu konten pesan.
`rust/src/api/sse.rs` memport `_decodeSseFrame`
(`connection_manager.dart`) apa adanya — otoritas event error, `[DONE]`,
anotasi partial/failed Hermes, event tool-progress/status/approval,
finish-reason, dan string error malformed yang sama. Wiring-nya batch:
semua frame lengkap dalam satu chunk stream didecode dalam satu panggilan
FFI sinkron, bukan per token; batch kecil tetap Dart dan kegagalan
library native fallback ke decoder Dart per frame.
`rust/src/api/speech.rs` memport `sanitizeTextForSpeech`
(`speech_text.dart`) dengan urutan pass yang sama; teks >= 256 karakter
ke Rust, teks pendek tetap Dart, fallback Dart bila native gagal.
Bench VM 1,5 CPU: 100 ribu frame token Dart `parseSseFrame` 269 ms vs
Rust batch decode+serialize 219 ms; sanitize teks 24.960 karakter x50
Dart 1.378 ms vs Rust 926 ms, output identik (12.599 karakter).
`libares_rust.so` host release 3.402.088 byte (sebelumnya 3.285.232).
Tes: cargo 25/25, clippy `-D warnings` bersih, flutter analyze targeted
bersih, flutter test speech+connection_manager 122/122.

Roadmap Rust dominan berikutnya: parsing markdown/konten pesan
(media_tags, rich_blocks), token counting/context/prompt, storage/
history/search, audio DSP, crypto bytes, orkestrasi agen, HTTP/TLS
terakhir. UI/platform/plugin/Keystore/audio session tetap Dart.

## Canonical wire murni + bounded gateway (Rust)

`rust/src/api/canonical.rs` memport bagian murni `canonical_wire.dart`:
kunci konfirmasi model dan kunci mutasi tertahan (sortir kunci top-level
urutan UTF-16, `confirm` dibuang untuk kunci konfirmasi), predikat
`retryableFence` dengan error datar, dan transformasi bentuk
`adaptResult`/`_receipt` (confirm_required, branch, deferred, reasoning,
ok, clarify.lock). Bookkeeping stateful (revisi, prompt, mutasi tertahan,
token konfirmasi, side effect receipt) tetap Dart; API publik dan kontrak
wire tidak berubah. Angka double non-integer membuat Rust menolak kunci
(`None`) dan Dart menghitung sendiri, karena format `jsonEncode` Dart
tidak diklaim sama di situ.
`rust/src/api/gateway_bounded.rs` memport keputusan bounded coordinator:
`_stateBytesWithinCapability`, outcome `_applyBoundedEvent`, dan guard
snapshot `_applyBoundedReconcilePage`. Reducer
`GatewayTurnRecoveryState`, `_entryFromState`, persistensi, dan observer
tetap Dart. Semua jalur fallback ke Dart original bila native gagal.
Bench VM 1,5 CPU jujur: kunci konfirmasi 100k Rust 999 ms vs Dart langsung
1.115 ms (sisi Dart tetap `jsonEncode` payload sebelum FFI); bentuk branch
100k Rust 430 ms vs Dart langsung 289 ms (Rust termasuk parse+serialize
JSON). Ini pemindahan logika inti, bukan klaim speedup.
`libares_rust.so` host release 3.792.192 byte (sebelumnya 3.747.744).
Tes: cargo 49/49, clippy `-D warnings` bersih, flutter analyze targeted
bersih, flutter test canonical_wire capture + gateway coordinator/recovery
133/133 (jalur fallback Dart; port Rust dicover golden test cargo).

## Message content text transforms (Rust)

`rust/src/api/message_content.rs` memport `normaliseDisplayText` dan
`stripToolResultText` dari `message_content.dart`: urutan replace
`\r\n`/`\n`/`\r` literal sama, strip blok `<untrusted_tool_result>`
non-greedy dengan word-boundary yang sama, trim memakai set whitespace
Dart. Teks >= 4096 karakter ke Rust sinkron, teks pendek tetap Dart,
fallback Dart original bila native gagal. Bench VM: strip teks ~12k
karakter x1000 = 63 ms. Tes: cargo message_content 2/2, clippy bersih,
flutter message_content 6/6 (jalur fallback; port Rust dicover golden
cargo).

## Barge-in echo guard (Rust)

`rust/src/api/barge_echo.rs` memport `isLikelyEcho` untuk input ASCII
(normalize, words, bigram ratio, opening echo, sliding window sama);
non-ASCII mengembalikan `None` supaya Dart mempertahankan semantik
Unicode-nya. Spoken >= 512 karakter ke Rust, fallback Dart original.
Bench VM: transcript 22 char lawan spoken 2.610 char x1000 = 1,2 dtk
(sliding window penuh, kasus terburuk tidak ada match). Tes: cargo
barge_echo 1/1, clippy bersih, flutter barge_in lulus.
