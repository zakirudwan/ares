// [SILENT] turn-end predicates (upstream 91891a41): a finished silent
// turn must not notify or turn a read chat unread; a failed or still
// open turn is never "silent", and a chat that was already unread stays
// unread.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/session.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/seen_chats.dart';
import 'package:hermes_android/nextgen/data/silent_reply.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/voice_live_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  NgChatController chatWith(
    String text, {
    bool open = false,
    bool failed = false,
  }) {
    final chat = NgChatController(
      HarnessGateway(harnessNextGenConnection()),
      sessionId: 's1',
    );
    chat.items.add(NgAssistantItem('2', open: open)..text = text);
    chat.lastTurnFailed = failed;
    return chat;
  }

  group('ngTurnEndedSilently', () {
    test('finished [SILENT] turn ended silently', () {
      expect(ngTurnEndedSilently(chatWith('[SILENT]')), isTrue);
      expect(ngTurnEndedSilently(chatWith('  [SILENT]\n')), isTrue);
    });

    test('failed turn is never silent', () {
      expect(ngTurnEndedSilently(chatWith('[SILENT]', failed: true)), isFalse);
    });

    test('still-open reply is never silent', () {
      expect(ngTurnEndedSilently(chatWith('[SILENT]', open: true)), isFalse);
    });

    test('ordinary and [SILENT] done replies are not silent', () {
      expect(ngTurnEndedSilently(chatWith('All done')), isFalse);
      expect(ngTurnEndedSilently(chatWith('[SILENT] done')), isFalse);
    });

    test('no assistant reply is not silent', () {
      final chat = NgChatController(
        HarnessGateway(harnessNextGenConnection()),
        sessionId: 's1',
      );
      expect(ngTurnEndedSilently(chat), isFalse);
    });
  });

  group('ngKeepSilentTurnSeen', () {
    Future<NgSeenStore> store() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return NgSeenStore(prefs, 'c1');
    }

    Session row({required double lastActive, double startedAt = 10}) => Session(
      id: 's1',
      title: 'Chat',
      model: 'm',
      source: 'test',
      messageCount: 2,
      isActive: false,
      preview: '',
      startedAt: startedAt,
      lastActive: lastActive,
    );

    test('read chat is marked looked at turn end', () async {
      final seen = await store();
      final before = DateTime.now().millisecondsSinceEpoch / 1000.0;
      ngKeepSilentTurnSeen(
        seen,
        's1',
        row: row(lastActive: 10),
        wasUnread: false,
      );
      expect(seen.chats.chats['s1'], greaterThanOrEqualTo(before));
    });

    test('future row activity wins over now', () async {
      final seen = await store();
      final future = DateTime.now().millisecondsSinceEpoch / 1000.0 + 3600;
      ngKeepSilentTurnSeen(
        seen,
        's1',
        row: row(lastActive: future),
        wasUnread: false,
      );
      expect(seen.chats.chats['s1'], future);
    });

    test('already-unread chat stays unread (no look recorded)', () async {
      final seen = await store();
      ngKeepSilentTurnSeen(
        seen,
        's1',
        row: row(lastActive: 10),
        wasUnread: true,
      );
      expect(seen.chats.chats.containsKey('s1'), isFalse);
    });
  });
}
