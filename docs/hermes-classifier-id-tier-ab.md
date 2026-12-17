# Classifier pertanyaan Indonesia Tier A/B (Hermes Prime)

Display-only: `messageAsksTheUser` -> `asksUser` -> sidebar needsYou.
Tidak ada notifikasi, tidak ada remote execution (tetap Off).

## Tier A — kuat, tanpa tanda tanya pun counts
- Imperatif sopan ke pembaca: `tolong|mohon + konfirmasi|cek|periksa|pilih|
  jawab|balas|putuskan|setujui|kirim|lanjutkan|bantu`
  ("Tolong konfirmasi pilihan ini.")
- Possessor -mu pada kata keputusan: `keputusanmu|persetujuanmu|jawabanmu|
  pilihanmu|konfirmasimu` ("Keputusanmu yang menentukan.")

## Tier B — lemah, wajib tanda tanya + penanda pembaca
- `apakah + mau|boleh|bisa|perlu|setuju|lanjut` langsung sesudahnya
  ("Apakah mau dilanjutkan?"). `apakah` sendirian tidak counts
  ("Apakah server sudah jalan?" = status, bukan ke pembaca), dan subjek
  orang ketiga sesudah apakah tidak counts ("Apakah dia mau lanjut?").
- Akhiran -kah: `bisakah|maukah|bolehkah|setujukah|perlukah`, kecuali
  diikuti dia/ia/mereka ("Maukah dia datang?" tidak counts).
- `bisa + tolong|dicek|dikonfirmasi|dilanjutkan|dibantu`
  ("Bisa dicek dulu?"). `bisa` sendirian tidak ("Sudah bisa jalan.").
- -mu pembaca: `menurutmu|punyamu|milikmu|maumu` + kata keputusan di atas.
  Bukan semua kata berakhiran -mu: `ilmu`, `tamu`, `bertemu` tidak counts.

## Pengetatan pola lama
- `setuju`/`lanjut` telanjang di pertanyaan tidak lagi counts
  ("Apakah dia setuju?", "Kapan prosesnya lanjut?"); yang counts:
  `kamu/anda/lo/lu setuju`, `apakah mau lanjut`, `lanjutkan`, `yang mana`
  (`mau lanjut` telanjang ikut match "Apakah dia mau lanjut?").

## Negasi / pengecualian
- `minta tolong ...` (minta tolong ke orang lain) tidak counts.
- Tetap: tag @agent, code span, `tidak perlu tindakan`,
  `sudah saya putuskan`, menunggu jawaban dari server.

## Fix CI menyertai batch ini
CI 4d296c4b merah 4 shard (sejak cec43869; ac3b60b0 hijau penuh).
Sebab paling masuk akal: `registerChat`/`unregisterChat` memanggil
`notifyListeners()` gateway sinkron dari konstruktor/dispose chat;
listener gateway adalah ListenableBuilder sidebar + generation-speed
scope, jadi notify saat build/dispose = markNeedsBuild di tengah build.
Fix: register/unregister hanya notify bila set needsYou benar-benar
berubah, dan notify-nya ditunda satu microtask (koalesen). Jalur
turn-end (`noteNeedsYouChanged` dari running setter/catch-up) tetap
sinkron. Log job CI tidak bisa diunduh tanpa admin (403), jadi ini
diagnosis dari anotasi chunk + diff, dibuktikan oleh CI berikutnya.
