# Hermes push relay — rencana gate live (belum beres, jangan diklaim)

Tanggal: 18 Des 2026. Konteks: `hermes-push-relay-v106.md`
(client menolak jujur bentuk relay-filtered, retry sesudah
gateway fix berhasil di tes). Yang belum ada: bukti live
lawan gateway relay mode asli. Dokumen ini rencana gate-nya
+ apa yang sudah bisa dijalankan aman di VM.

## Status jujur saat ini

- Gate live relay **belum pernah jalan**. Tidak ada klaim
  push live beres.
- Harness evidence101 (VM, `~/workspace/hermes-live-evidence/`,
  serve lokal + stub + `test/live_hermes_v102_test.dart`)
  tidak punya gate push sama sekali: 17 gate
  rust/status/login/ws/session/group/webhook/cron/negative.
- Home evidence101 hanya punya plugin
  `hermes-mobile-app-connector` (+qqbot/weixin). Plugin
  `mobile-push` dan `ares-push-relay` **tidak terpasang** di
  sana, jadi capabilities lawan home itu hanya akan 404 —
  itu bukti plugin absen, bukan bukti relay jalan/gagal.
  Memasang plugin = perubahan server, di luar batch
  semantics ini, butuh keputusan + runbook
  `mobile-push-server.md`.
- Register-confirm-events-revoke penuh butuh endpoint
  distributor asli + subscriber keys native + challenge
  terenkripsi diterima perangkat. Itu tidak bisa dibuktikan
  dari VM tanpa HP asli/distributor; endpoint sintetis
  buatan sendiri hanya membuktikan script kita, bukan
  pengiriman ke HP. `mobile-push-android.md` juga mencatat:
  belum ada tes end-to-end perangkat/distributor terhubung,
  itu syarat sebelum mengklaim delivery perangkat bekerja.

## Yang sudah dikerjakan aman di VM (batch ini)

`scripts/push_relay_live_gate.py` — probe **read-only**
stage 1, satu GET, nol mutasi/registrasi:

- `GET {base}/api/plugins/mobile-push/capabilities`
  (opsional `?profile=`), persis endpoint
  `MobilePushApi.capabilities()`.
- Verdict: 200 + `schema=1` + `registration_fence=1` +
  `enabled=true` + `transports` memuat `webpush` + VAPID
  public key valid struktur (decode 65 byte, prefix 0x04)
  = `webpush_ready` (exit 0). Bentuk relay-filtered pra-fix
  (transports kosong/asing) = exit 2, penolakan jujur yang
  memang diharapkan dari app. HTTP/auth error exit 3,
  malformed exit 4.
- Keamanan: kredensial hanya dari env
  (`HERMES_GATE_COOKIE` / `HERMES_GATE_TOKEN` /
  `HERMES_GATE_USER`+`HERMES_GATE_PASS`), tidak pernah argv,
  tidak pernah dicetak. Nilai VAPID public key tidak pernah
  dicetak — hanya `present/decoded_len/uncompressed_point`.
  Body error tidak dicetak.
- `--self-test`: stub lokal 8 kasus (ready, filtered, 404,
  bool-schema, junk/padded/standard VAPID, no-modes) + cek
  redirect tidak diikuti, ter-wire di CI pr-quality.yml.
  Itu membuktikan script-nya, **bukan** relay live.

Cara jalan lawan gateway asli (operator, kredensial di env
shell sendiri, jangan ditempel ke chat/log):

```sh
HERMES_GATE_COOKIE=... python3 scripts/push_relay_live_gate.py \
  --base-url https://<gateway> [--profile <nama>]
```

## Rencana gate live penuh (urutan, semua harus hijau)

Prasyarat: gateway Hermes Agent >= v1.0.6 relay mode,
plugin `mobile-push` terpasang+enabled+operator
mengotorisasi login dashboard terverifikasi (runbook
`mobile-push-server.md`), adapter `push` terdaftar di
gateway (bukan tersaring relay), versi gateway terikat
dicatat di evidence.

1. **Capabilities relay**: probe stage 1 di atas exit 0.
   Catat transports + session_scope_modes; VAPID hanya
   bentuk, bukan nilai. Bentuk filtered = gate gagal jujur,
   berhenti, jangan lanjut registrasi.
2. **Adapter terdaftar**: bukti server-side adapter `push`
   muncul di daftar adapter/platform gateway sesudah
   restart relay mode (bukan hanya capabilities 200).
   Restart gateway sekali, ulangi stage 1 — hasil harus
   tetap ready (regresi v1.0.6 persis di sini).
3. **Register**: dari HP asli, enable background
   notifications, izin notifikasi diterima, status sampai
   Pending lalu Active (pending bukan active). Endpoint +
   keys tidak dicatat di evidence/log.
4. **Confirm**: challenge terenkripsi diterima perangkat,
   confirm generation yang sama diterima server. Bukti:
   status Active di app + event feed terbaca dengan
   authority installation/generation cocok.
5. **Events + notifikasi**: picu turn selesai/error/input
   dari sesi dalam scope; notifikasi generik muncul di HP
   (app background, lalu proses dimatikan — bukan force
   stop, force stop memang memblokir). Tap notifikasi
   membuka sesi yang benar lewat event feed terautentikasi,
   bukan URL dari payload. Catat latensi kasar, bukan isi.
6. **Revoke**: disable di HP; server DELETE diterima,
   registrasi lama tidak bisa diaktifkan lagi oleh retry,
   event sesudah revoke tidak menghasilkan notifikasi.
   Enable ulang = installation baru, ulangi 3-5 ringkas.
7. **Negatif**: scope sesi di luar allowlist tidak
   menghasilkan event; hint generation/nonce salah ditolak
   native; capabilities filtered (simulasi pra-fix di tes
   client sudah ada) tetap ditolak tanpa permission prompt.

Evidence per gate: timestamp, versi gateway, hasil
stage 1 (teredaksi), status app, ada/tidak notifikasi.
Dilarang di evidence: endpoint, subscriber keys
(p256dh/auth), VAPID private key, challenge/proof, cookie/
token/password, isi sesi/notifikasi.

## Blocker

- **HP asli**: tahap 3-6 mutlak butuh HP Android asli +
  distributor berfungsi (Play Services/ntfy). Cloud phone/
  emulator tidak membuktikan delivery.
- **Server**: butuh gateway relay mode v1.0.6+ dengan
  plugin mobile-push terpasang dan login terotorisasi —
  keputusan operator, bukan batch client. Boxd
  pale-tide/hermes-orkut tidak disentuh batch ini.
- Sesudah gate hijau pun delivery tetap best-effort
  (baterai/distributor bisa menunda); klaim yang sah hanya
  "terbukti jalan di perangkat+gateway itu pada tanggal
  itu", bukan jaminan umum.
