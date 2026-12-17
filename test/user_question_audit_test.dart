// Audit cases for messageAsksTheUser priority/guards: negation strips
// its phrase (question tag after it silent, ask after a contrast
// counts), third-person apakah/-kah and bisa...oleh stay silent,
// explicit non-reader subjects (noun modifier, -mu subject, person's
// name) and other-party waits (name/phrase/-mu possessor, dulu before
// dari) stay silent, settled -mu stays silent, tolong/bisa verb
// morphology counts, anchored bare asks count, whitespace is
// normalized.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/user_question.dart';

void main() {
  void asks(List<String> texts) {
    for (final text in texts) {
      expect(messageAsksTheUser(text), isTrue, reason: text);
    }
  }

  void silent(List<String> texts) {
    for (final text in texts) {
      expect(messageAsksTheUser(text), isFalse, reason: text);
    }
  }

  test('negation wins even inside a question sentence', () {
    silent([
      'Tidak perlu tindakan dari kamu, setuju?',
      'Sudah saya putuskan, mau lanjut?',
      'Sudah diputuskan, lanjutkan?',
      'No action needed from you, can you confirm?',
      'Ngak perlu dijawab, bisa dicek?',
      'Dia bisa cek log-nya?',
      'Tidak perlu konfirmasi dari kamu, oke?',
    ]);
    // A negation in its own sentence does not hide a later real ask.
    asks(['Tidak perlu tindakan sekarang. Tolong konfirmasi besok ya.']);
  });

  test('third-person apakah/-kah guards incl. beliau and comma', () {
    silent([
      'Apakah mau dia lanjut?',
      'Apakah bisa mereka datang besok?',
      'Apakah setuju beliau dengan rencana ini?',
      'Apakah boleh ia masuk?',
      'Maukah beliau datang besok?',
      'Maukah, dia yang lanjut?',
      'Bisakah, beliau cek log-nya?',
      'Setujukah mereka dengan usulan itu?',
      'Haruskah dia yang kirim?',
    ]);
    asks([
      'Apakah mau lanjut?',
      'Maukah, kamu lanjut?',
      'Bisakah dicek olehmu?',
    ]);
  });

  test('bisa passive by someone else is silent, by reader counts', () {
    silent([
      'Bisa dicek oleh dia?',
      'Bisakah dilanjutkan oleh tim?',
      'Bisa tolong dicek oleh mereka?',
    ]);
    asks([
      'Bisa dicek olehmu?',
      'Bisa dicek oleh kamu?',
      'Bisa\u00a0dicek dulu?',
    ]);
  });

  test('-mu settled/denied guards; izinmu/pendapatmu are Tier A', () {
    asks([
      'Izinmu yang saya tunggu.',
      'Pendapatmu bagaimana soal ini?',
      'Keputusanmu yang menentukan.',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Bukan keputusanmu, tolong konfirmasi ya.',
    ]);
    silent([
      'Keputusanmu sudah final.',
      'Keputusanmu sudah saya terima.',
      'Bukan keputusanmu yang menentukan.',
      'Tidak perlu izinmu untuk ini.',
      'Izinmu tidak perlu untuk langkah ini.',
      'Pendapatmu bukan yang dipakai di sini.',
    ]);
  });

  test('tolong verb morphology: suffixes, di- passive, lihat/baca/kabari', () {
    asks([
      'Tolong konfirmasikan pilihan ini.',
      'Tolong ceklah log-nya.',
      'Tolong bantuannya ya.',
      'Mohon dicek dulu sebelum kirim.',
      'Tolong dikonfirmasi ya.',
      'Tolong dibaca dulu draft-nya.',
      'Tolong lihat hasil build-nya.',
      'Tolong baca pesan terakhir.',
      'Tolong kabari kalau sudah siap.',
      'Mohon dikabari perkembangannya.',
      'Tolong putuskan hari ini.',
      'Tolong diputuskan hari ini.',
      'Tolong setujui permintaan itu.',
      'Tolong lanjutkan prosesnya.',
    ]);
    silent(['Saya minta tolong cek ke dia.', 'Tolongannya sudah datang.']);
  });

  test('bisa + active verb, apakah saya/aku/gue, haruskah', () {
    asks([
      'Bisa cek log-nya?',
      'Bisa kirim file-nya sekarang?',
      'Bisa bantu saya sebentar?',
      'Bisa lihat error ini?',
      'Bisa kabari saya nanti?',
      'Apakah saya boleh lanjut?',
      'Apakah aku bisa kirim sekarang?',
      'Apakah gue perlu datang?',
      'Haruskah saya lanjutkan?',
      'Haruskah dilanjutkan sekarang?',
    ]);
    silent([
      'Sudah bisa jalan sekarang.',
      'Apakah dia bisa kirim file-nya?',
      'Haruskah dia datang?',
    ]);
  });

  test('anchored bare asks only', () {
    asks(['Setuju?', 'Lanjut?', 'Mau lanjut?', 'Build siap. Setuju?']);
    silent([
      'Dia setuju?',
      'Prosesnya lanjut?',
      'Apakah dia mau lanjut?',
      'Setuju dengan rencana dia?',
    ]);
  });

  test('whitespace is normalized', () {
    asks([
      'Tolong   konfirmasi   pilihan ini.',
      'Apakah\tmau   lanjut?',
      'Menunggu   konfirmasimu.',
      'Bisa\u00a0dicek dulu?',
      'Keputusan    kamu yang menentukan.',
    ]);
  });

  test('menunggu/perlu/ditunggu konfirmasi|izin, giliranmu/terserahmu', () {
    asks([
      'Menunggu konfirmasi untuk lanjut.',
      'Menunggu izin dulu sebelum deploy.',
      'Perlu konfirmasi sebelum kirim.',
      'Perlu izin untuk menghapus file ini.',
      'Ditunggu konfirmasinya ya.',
      'Ditunggu izinnya.',
      'Menunggu konfirmasi dari kamu.',
      'Giliranmu sekarang.',
      'Terserahmu saja pilih yang mana.',
    ]);
    silent([
      'Menunggu konfirmasi dari sistem.',
      'Perlu izin dari admin dulu.',
      'Menunggu jawaban dari server.',
      'Bukan giliranmu sekarang.',
    ]);
  });

  // Reviewer regression class 1: explicit non-reader subject makes
  // bisa + active verb / haruskah / apakah harus silent; the same ask
  // without a subject (or with a reader subject) still counts.
  test('explicit non-reader subject silent, no subject counts', () {
    silent([
      'Sistem bisa cek log-nya?',
      'Tim bisa kirim file-nya?',
      'Server bisa bantu proses ini?',
      'Tim bisa tolong cek log-nya?',
      'Timnya bisa konfirmasi jadwal?',
      'Tim kami bisa kirim file-nya?',
      'Admin bisa periksa log-nya?',
      'Atasan bisa setujui permintaan itu?',
      'Pihak lain bisa konfirmasi?',
      'Bisa sistem cek log-nya?',
      'Bisa servernya bantu?',
      'Bisa tim kami kirim file-nya?',
      'Bisa pihak lain konfirmasi?',
      'Bisakah tim kirim file-nya?',
      'Bisakah tim lanjutkan?',
      'Apakah bisa sistem cek log-nya?',
      'Apakah bisa sistem lanjutkan prosesnya?',
      'Apakah sistem bisa cek log-nya?',
      'Apakah sistem lanjutkan prosesnya?',
      'Apakah tim mau lanjutkan prosesnya?',
      'Apakah perlu tim datang?',
      'Haruskah tim kirim file ini?',
      'Haruskah tim lanjutkan prosesnya?',
      'Haruskah server restart sekarang?',
      'Haruskah sistemnya restart?',
      'Apakah harus server restart?',
      'Apakah harus tim yang kirim?',
      'Perlukah tim datang?',
      'Maukah tim lanjut?',
    ]);
    asks([
      'Bisa cek log-nya?',
      'Bisa kirim file-nya?',
      'Bisakah cek log-nya?',
      'Haruskah dilanjutkan sekarang?',
      'Haruskah lanjutkan prosesnya?',
      'Apakah harus dilanjutkan?',
      'Apakah bisa dicek dulu?',
      'Apakah mau lanjutkan prosesnya?',
      'Bisa kamu cek log-nya?',
      'Bisa anda cek log-nya?',
      'Kamu bisa cek log-nya?',
      'Haruskah kamu kirim file ini?',
      'Haruskah anda kirim file ini?',
      'Apakah kamu bisa cek log-nya?',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Sistem bisa cek log, tapi bisa kamu konfirmasi hasilnya?',
    ]);
  });

  // Reviewer regression class 2: ditunggu/perlu/menunggu
  // konfirmasi|izin|jawaban from another party stays silent; reader
  // source and bare waits still count.
  test('wait/need on another party silent, reader source counts', () {
    silent([
      'Ditunggu konfirmasi dari sistem.',
      'Ditunggu jawaban dari server.',
      'Ditunggu konfirmasi dari Budi.',
      'Ditunggu konfirmasi tim ya.',
      'Menunggu konfirmasi tim.',
      'Perlu konfirmasi timnya.',
      'Menunggu konfirmasi pihak lain.',
      'Perlu izin atasan dulu.',
      'Menunggu izin atasan.',
      'Ditunggu izin atasan.',
      'Ditunggu izinnya atasan.',
      'Perlu konfirmasi dari tim.',
      'Menunggu jawaban tim.',
      'Ditunggu jawaban mereka.',
      'Menunggu persetujuan atasan.',
      'Perlu izin admin dulu.',
    ]);
    asks([
      'Ditunggu konfirmasi dari kamu.',
      'Ditunggu konfirmasi darimu ya.',
      'Menunggu konfirmasi darimu.',
      'Ditunggu konfirmasinya ya.',
      'Ditunggu jawabanmu ya.',
      'Menunggu konfirmasi untuk lanjut.',
      'Perlu izin untuk menghapus file ini.',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Perlu izin atasan, tapi tolong konfirmasi jadwalnya.',
    ]);
  });

  // Reviewer regression class 3: negation strips its phrase instead of
  // killing the sentence. Ask after a contrast counts; the existing
  // question-tag cases stay silent.
  test('negation strips phrase, ask after contrast counts', () {
    asks([
      'Tidak perlu konfirmasi untuk langkah ini, tapi bisa cek log-nya?',
      'Sudah saya putuskan formatnya, namun apakah kamu setuju '
          'dengan jadwalnya?',
      'No action needed on the deploy, but can you confirm the schedule?',
      'Tidak perlu tindakan sekarang, tapi tolong konfirmasi jadwalnya.',
      'Tidak perlu izin untuk ini, tetapi setuju?',
      'Sudah diputuskan formatnya, tapi mau lanjut?',
      'No action needed; can you confirm?',
      // Distinct polite imperative, no contrast needed.
      'Tidak perlu konfirmasi, tolong cek log-nya ya.',
      'Tolong konfirmasi jadwal, tidak perlu izin untuk sisanya.',
    ]);
    silent([
      'Tidak perlu tindakan dari kamu, setuju?',
      'Sudah saya putuskan, mau lanjut?',
      'Sudah diputuskan, lanjutkan?',
      'No action needed from you, can you confirm?',
      'Ngak perlu dijawab, bisa dicek?',
      'Tidak perlu konfirmasi dari kamu, oke?',
      "I don't need your approval.",
      'Tidak perlu tindakan, tapi prosesnya jalan.',
    ]);
  });

  // Re-review class 1: subject with a noun modifier ("tim IT",
  // "pimpinan perusahaan") is still a non-reader subject in every
  // modal construction.
  test('subject with noun modifier silent', () {
    silent([
      'Tim IT bisa cek log-nya?',
      'Pimpinan perusahaan bisa setujui permintaan itu?',
      'Kepala tim bisa konfirmasi jadwal?',
      'Tim support bisa bantu proses ini?',
      'Haruskah tim IT kirim file ini?',
      'Apakah pimpinan perusahaan bisa konfirmasi jadwal?',
      'Apakah bisa tim IT lanjutkan prosesnya?',
      'Bisa tim IT cek log-nya?',
      'Bisakah pimpinan perusahaan setujui permintaan itu?',
    ]);
    asks([
      'Bisa kamu cek log-nya?',
      'Nanti bisa kirim?',
      'Bisa nanti kirim file-nya?',
      'Sekarang bisa cek log-nya?',
      // A fronted -nya object is not a subject.
      'Log-nya bisa dicek?',
      'File-nya bisa kirim sekarang?',
    ]);
  });

  // Re-review class 2: a -mu subject is another party, not the reader
  // ("atasanmu bisa setujui?"), in every modal construction.
  test('-mu subject silent', () {
    silent([
      'Atasanmu bisa setujui permintaan itu?',
      'Timmu bisa kirim file-nya?',
      'Kakakmu bisa bantu saya?',
      'Haruskah atasanmu kirim file ini?',
      'Apakah atasanmu bisa cek log-nya?',
      'Apakah bisa bosmu konfirmasi jadwal?',
      'Bisa bosmu konfirmasi jadwal?',
    ]);
    asks(['Menurutmu bisa cek log-nya?', 'Keputusanmu yang menentukan.']);
  });

  // Re-review class 3: a person's name as subject of bisa/haruskah/
  // apakah stays silent; the reader subject still counts.
  test('person name subject silent', () {
    silent([
      'Budi bisa cek log-nya?',
      'Budi Santoso bisa kirim file-nya?',
      'Haruskah Budi kirim file ini?',
      'Haruskah Budi nanti kirim file ini?',
      'Apakah Budi bisa cek log-nya?',
      'Apakah bisa Budi cek log-nya?',
      'Bisakah Budi lanjutkan prosesnya?',
      'Bisa Budi cek log-nya?',
      'Maukah Rina lanjut?',
      'Apakah Rina mau lanjutkan prosesnya?',
    ]);
    asks([
      'Bisa kamu cek log-nya?',
      'Haruskah kamu kirim file ini?',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Apakah Budi bisa cek log, tapi bisa kamu konfirmasi hasilnya?',
    ]);
  });

  // Re-review class 4: wait possessor as a name, a phrase, or a -mu
  // noun stays silent; bare/reader waits still count.
  test('wait possessor name/phrase/-mu silent, bare wait counts', () {
    silent([
      'Menunggu konfirmasi Budi.',
      'Perlu izin Budi dulu.',
      'Ditunggu konfirmasi Budi ya.',
      'Perlu konfirmasi Budi Santoso.',
      'Menunggu konfirmasi kepala tim.',
      'Perlu izin kepala tim dulu.',
      'Ditunggu jawaban kepala divisi.',
      'Menunggu konfirmasi atasanmu.',
      'Perlu izin atasanmu dulu.',
      'Ditunggu konfirmasi tim IT.',
      'Menunggu persetujuan pimpinan perusahaan.',
      'Menunggu konfirmasi kakakmu.',
    ]);
    asks([
      'Ditunggu konfirmasi ya.',
      'Ditunggu konfirmasi untuk lanjut.',
      'Ditunggu konfirmasi dari kamu.',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Menunggu konfirmasi Budi, tapi tolong konfirmasi jadwalnya.',
    ]);
  });

  // Lowercase department/organisation noun as wait possessor stays
  // silent ("menunggu konfirmasi legal"); a bare topic noun after the
  // wait noun is not a possessor, so that wait still counts.
  test('dept/org possessor wait silent, topic wait counts', () {
    silent([
      'Menunggu konfirmasi legal.',
      'Menunggu konfirmasi legal ya.',
      'Ditunggu persetujuan finance.',
      'Menunggu persetujuan direksi.',
      'Perlu konfirmasi manajemen.',
      'Menunggu konfirmasi keuangan.',
      'Ditunggu konfirmasi hrd.',
      'Menunggu konfirmasi operasional.',
      'Perlu konfirmasi akuntansi.',
      'Menunggu konfirmasi pemasaran.',
      'Ditunggu jawaban logistik.',
      'Menunggu persetujuan direksi perusahaan.',
      'Perlu konfirmasi departemen keuangan.',
      'Menunggu konfirmasi divisi legal.',
      'Ditunggu konfirmasi bagian keuangan.',
      'Keuangan bisa konfirmasi anggaran?',
    ]);
    asks([
      'Menunggu konfirmasi jadwal.',
      'Perlu konfirmasi jadwal dulu.',
      'Menunggu konfirmasi anggaran.',
      'Ditunggu konfirmasi anggaran ya.',
      'Menunggu konfirmasi deploy.',
      'Ditunggu konfirmasi deploy ya.',
      'Menunggu konfirmasi pembayaran.',
      'Perlu konfirmasi pembayaran untuk lanjut.',
      // Guarded phrase stripped, the real ask in the sentence remains.
      'Menunggu konfirmasi legal, tapi tolong konfirmasi jadwalnya.',
    ]);
  });

  // Re-review class 5: "dulu" before dari/oleh does not hide another
  // party's wait; a reader source after dulu still counts.
  test('dulu before dari silent, reader source counts', () {
    silent([
      'Ditunggu konfirmasi dulu dari sistem.',
      'Menunggu konfirmasi dulu dari Budi.',
      'Perlu izin dulu dari atasan.',
      'Ditunggu jawabannya dulu dari server.',
      'Menunggu izin dulu dari kepala tim.',
      'Bisa dicek dulu oleh dia?',
    ]);
    asks([
      'Ditunggu konfirmasi dulu dari kamu.',
      'Ditunggu konfirmasi dulu ya.',
      'Bisa dicek dulu olehmu?',
    ]);
  });
}
