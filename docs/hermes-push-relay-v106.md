# Hermes v1.0.6 push relay — verifikasi Hermes Prime

Feed: Hermes Agent v1.0.6 fix server-side, relay mode menyaring adapter
`push` send-only sehingga pairing sukses tapi push disconnected dan restart
gateway tidak membantu. Advice rilis: retry mobile setup sesudah gateway
v1.0.6.

Yang diverifikasi di client (bukan cuma kontrak):

1. Bentuk pra-fix di capabilities (`transports` tanpa `webpush`, kosong atau
   transport asing saja) ditolak jujur: enableAutomatic throw, tanpa
   permission/enable native, tanpa opt-in diam-diam.
2. Sesudah gateway fix (`transports: ['webpush']`), retry setup pada service
   yang sama berhasil — state gagal tidak nyangkut permanen.
3. Tes push existing tetap hijau; CI hijau per head_sha.

Di luar cakupan batch ini: gate live relay mode lawan gateway asli
(capabilities 200 + adapter push terdaftar + versi terikat 1.0.6) — evidence101
tidak punya gate push sama sekali. Jurnal atomik tetap terakhir.
