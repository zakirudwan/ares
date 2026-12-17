// user_question -> needsYou wiring (Ares v5.5): a finished assistant
// reply whose prose asks the reader to respond lights the sidebar
// "waiting" attention, display-only. Agent-tagged questions, code spans,
// [SILENT], streaming rows and running turns never do. Indonesian
// questions/decisions aimed at the reader count too.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/voice_live_harness.dart';

void main() {
  late HarnessGateway gateway;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gateway = HarnessGateway(harnessNextGenConnection());
  });

  NgChatController chatWith(String text, {bool open = false}) {
    final chat = NgChatController(gateway, sessionId: 'stored')
      ..runtimeId = 'stored';
    chat.items.addAll([
      NgUserItem('1', 'ping'),
      NgAssistantItem('2', open: open)..text = text,
    ]);
    return chat;
  }

  test('finished prose question asks the user and joins needsYou', () {
    final chat = chatWith('The build is ready. Should I ship this?');
    expect(chat.asksUser, isTrue);
    expect(gateway.needsYou, contains('stored'));
    chat.dispose();
  });

  test('decision phrase without question mark counts', () {
    final chat = chatWith('Waiting on you.');
    expect(chat.asksUser, isTrue);
    chat.dispose();
  });

  test('agent-tagged, code span and plain statements do not', () {
    for (final text in [
      '@ares can you check the build?',
      'See `can you?` in the sample.',
      'The build is ready.',
      'No action needed from you.',
    ]) {
      final chat = chatWith(text);
      expect(chat.asksUser, isFalse, reason: text);
      expect(gateway.needsYou, isNot(contains('stored')), reason: text);
      chat.dispose();
    }
  });

  test('Indonesian question and decision phrases ask the user', () {
    for (final text in [
      'Build-nya siap. Boleh saya kirim sekarang?',
      'Mau lanjut yang mana?',
      'Keputusan kamu yang menentukan.',
      'Menunggu persetujuanmu.',
      'Pilih salah satu ya.',
    ]) {
      final chat = chatWith(text);
      expect(chat.asksUser, isTrue, reason: text);
      chat.dispose();
    }
    for (final text in [
      'Build-nya siap dan sudah saya putuskan.',
      'Tidak perlu tindakan dari kamu.',
      '@ares bisa kamu cek build-nya?',
      'Menunggu jawaban dari server.',
    ]) {
      final chat = chatWith(text);
      expect(chat.asksUser, isFalse, reason: text);
      chat.dispose();
    }
  });

  test('[SILENT] never asks', () {
    final chat = chatWith('[SILENT]');
    expect(chat.asksUser, isFalse);
    chat.dispose();
  });

  test('streaming row and running turn do not ask yet', () {
    final streaming = chatWith('Should I ship this?', open: true);
    expect(streaming.asksUser, isFalse);
    streaming.dispose();

    final running = chatWith('Should I ship this?')..running = true;
    expect(running.asksUser, isFalse);
    var notified = 0;
    gateway.addListener(() => notified++);
    running.running = false;
    expect(running.asksUser, isTrue);
    expect(notified, greaterThan(0));
    expect(gateway.needsYou, contains('stored'));
    running.dispose();
  });

  test('trailing command/notice cards do not hide the ask', () {
    final chat = chatWith('Should I ship this?');
    chat.items.add(NgCommandItem('c1', '/title Trip', time: DateTime(2026)));
    chat.items.add(NgNoticeItem('n1', 'done'));
    expect(chat.asksUser, isTrue);
    expect(gateway.needsYou, contains('stored'));
    var notified = 0;
    gateway.addListener(() => notified++);
    gateway.unregisterChat(chat);
    expect(notified, greaterThan(0));
    expect(gateway.needsYou, isNot(contains('stored')));
    chat.dispose();
  });

  test('a later user turn clears the ask', () {
    final chat = chatWith('Should I ship this?');
    expect(chat.asksUser, isTrue);
    chat.items.add(NgUserItem('3', 'yes'));
    expect(chat.asksUser, isFalse);
    chat.dispose();
  });
}
