// Audit cases for messageAsksTheUser priority/guards: negation wins in
// question sentences, third-person apakah/-kah and bisa...oleh stay
// silent, settled -mu stays silent, tolong/bisa verb morphology counts,
// anchored bare asks count, whitespace is normalized.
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

  test('tolong verb morphology: suffixes, di- passive, lihat/baca/kabari',
      () {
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

  test('menunggu/perlu/ditunggu konfirmasi|izin, giliranmu/terserahmu',
      () {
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
}
