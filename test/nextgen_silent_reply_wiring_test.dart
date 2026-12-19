// Bubbles [SILENT] display-only wiring (Ares v5.5, upstream e372d6c7): a
// silent assistant reply never flashes while streaming and never shows
// the token, its action row, or its reaction strip -- in either bubble
// layout. A silent reply that used tools or thought still shows that
// work; with neither, the whole row is suppressed. '[SILENT] done' is
// ordinary text. The item always stays in chat.items; auto-read never
// speaks the token.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/presentation/transcript_reading.dart'
    show MessageReaction;
import 'package:hermes_android/core/services/auto_speak_replies.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/read_aloud.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/voice_live_harness.dart';

class _RecordingReadAloud extends NgReadAloud {
  _RecordingReadAloud() : super(speaker: HarnessReplySpeaker());
  final reads = <String>[];
  @override
  Future<void> read(String key, String text) async => reads.add(text);
}

void main() {
  late HarnessGateway gateway;
  late _RecordingReadAloud reader;

  setUp(() {
    SharedPreferences.setMockInitialValues({'verbose_mode': false});
    autoSpeakRepliesEnabled.value = true;
    AutoReadLedger.reset();
    gateway = HarnessGateway(harnessNextGenConnection());
    reader = _RecordingReadAloud();
  });

  tearDown(() {
    autoSpeakRepliesEnabled.value = false;
    nextGenSeparateReplyBubbles.value = false;
  });

  Future<NgChatController> show(
    WidgetTester tester,
    NgAssistantItem reply,
  ) async {
    final chat = NgChatController(gateway, sessionId: 'stored')
      ..runtimeId = 'stored';
    chat.items.addAll([NgUserItem('1', 'ping'), reply]);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: NgScope(
          connManager: ConnectionManager(prefs),
          gateway: gateway,
          connections: [gateway.connection],
          switchTo: (_) async {},
          addGateway: () async {},
          signOut: (_) async {},
          reload: () async {},
          signInAgain: () async {},
          child: Scaffold(
            body: NgChatView(
              chat: chat,
              onOpenSidebar: () {},
              onNewChat: () {},
              readAloudFactory: () => reader,
            ),
          ),
        ),
      ),
    );
    await settleLive(tester);
    return chat;
  }

  testWidgets('streaming prefix [SIL does not flash', (tester) async {
    final reply = NgAssistantItem('2', open: true)..text = '[SIL';
    final chat = await show(tester, reply);
    expect(find.textContaining('[SIL'), findsNothing);
    expect(find.textContaining('ping'), findsWidgets);
    // Data is kept; only display is suppressed.
    expect(chat.items, hasLength(2));
    expect((chat.items.last as NgAssistantItem).text, '[SIL');
    await unmountLive(tester);
  });

  testWidgets('final [SILENT] does not show', (tester) async {
    final reply = NgAssistantItem('2', open: false)..text = '[SILENT]';
    final chat = await show(tester, reply);
    expect(find.textContaining('[SILENT]'), findsNothing);
    expect(find.textContaining('ping'), findsWidgets);
    expect(chat.items, hasLength(2));
    expect((chat.items.last as NgAssistantItem).text, '[SILENT]');
    await unmountLive(tester);
  });

  testWidgets("'[SILENT] done' shows as ordinary text", (tester) async {
    final reply = NgAssistantItem('2', open: false)..text = '[SILENT] done';
    await show(tester, reply);
    expect(find.textContaining('[SILENT] done'), findsWidgets);
    await unmountLive(tester);
  });

  testWidgets('silent reply with tools shows work, never the token', (
    tester,
  ) async {
    final reply = NgAssistantItem('2', open: false)
      ..text = '[SILENT]'
      ..tools.add(NgTool(id: 't1', name: 'web_search'));
    final chat = await show(tester, reply);
    expect(find.textContaining('web_search'), findsWidgets);
    expect(find.textContaining('[SILENT]'), findsNothing);
    expect(chat.items, hasLength(2));
    await unmountLive(tester);
  });

  // Matrix: bubbles on/off x tools/reasoning, plus streaming [SIL with
  // tools. In every cell the token, the Copy action, and the assistant
  // reaction strip stay hidden (the one MessageReaction left is the
  // user row's), while the work itself stays visible.
  for (final bubbles in [false, true]) {
    for (final work in ['tools', 'reasoning', 'streaming-tools']) {
      testWidgets(
        'silent matrix bubbles=${bubbles ? 'on' : 'off'} work=$work',
        (tester) async {
          nextGenSeparateReplyBubbles.value = bubbles;
          final reply = NgAssistantItem('2', open: work == 'streaming-tools')
            ..text = work == 'streaming-tools' ? '[SIL' : '[SILENT]';
          if (work == 'reasoning') {
            reply.reasoning = 'checked the logs first';
          } else {
            reply.tools.add(NgTool(id: 't1', name: 'web_search'));
          }
          final chat = await show(tester, reply);
          expect(
            find.textContaining(
              work == 'streaming-tools' ? '[SIL' : '[SILENT]',
            ),
            findsNothing,
            reason: 'bubbles=$bubbles work=$work token leaked',
          );
          if (work == 'reasoning') {
            expect(
              find.byIcon(Icons.psychology_outlined),
              findsOneWidget,
              reason: 'bubbles=$bubbles reasoning disclosure missing',
            );
          } else {
            expect(
              find.textContaining('web_search'),
              findsWidgets,
              reason: 'bubbles=$bubbles work=$work tool row missing',
            );
          }
          expect(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == 'Copy',
            ),
            findsNothing,
            reason: 'bubbles=$bubbles work=$work Copy action leaked',
          );
          expect(
            find.byType(MessageReaction),
            findsOneWidget,
            reason: 'bubbles=$bubbles work=$work reaction strip leaked',
          );
          expect(chat.items, hasLength(2));
          await unmountLive(tester);
        },
      );
    }
  }

  testWidgets('a [SILENT] reply completing while open is never auto-read', (
    tester,
  ) async {
    final chat = NgChatController(gateway, sessionId: 'stored')
      ..runtimeId = 'stored'
      ..debugApplyHistory(const [
        {'role': 'user', 'content': 'Q'},
        {'role': 'assistant', 'content': 'Old reply.'},
      ]);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: NgScope(
          connManager: ConnectionManager(prefs),
          gateway: gateway,
          connections: [gateway.connection],
          switchTo: (_) async {},
          addGateway: () async {},
          signOut: (_) async {},
          reload: () async {},
          signInAgain: () async {},
          child: Scaffold(
            body: NgChatView(
              chat: chat,
              onOpenSidebar: () {},
              onNewChat: () {},
              readAloudFactory: () => reader,
            ),
          ),
        ),
      ),
    );
    await settleLive(tester);
    void emit(String type, [Map<String, dynamic>? data]) => gateway.debugEmit(
      StreamEvent(type: type, data: data ?? const {}, sessionId: 'stored'),
    );
    emit('message.start');
    await settleLive(tester);
    emit('message.delta', {'text': '[SILENT]'});
    emit('message.complete', {'status': 'complete'});
    await settleLive(tester);
    expect(reader.reads, isEmpty);
    expect(find.textContaining('[SILENT]'), findsNothing);
    expect(
      chat.items.whereType<NgAssistantItem>().map((i) => i.text),
      contains('[SILENT]'),
    );
    await unmountLive(tester);
  });

  // Find-in-transcript must never match the silent token, even when the
  // row itself stays visible because it carries tools/reasoning (the
  // entries predicate is speech suppression, not row suppression).
  for (final work in ['tools', 'reasoning', 'streaming']) {
    testWidgets('find never matches silent token work=$work', (tester) async {
      final reply = NgAssistantItem('2', open: work == 'streaming')
        ..text = work == 'streaming' ? '[SIL' : '[SILENT]';
      if (work == 'reasoning') {
        reply.reasoning = 'checked the logs first';
      } else {
        reply.tools.add(NgTool(id: 't1', name: 'web_search'));
      }
      await show(tester, reply);
      await tester.tap(find.byTooltip('Find in transcript'));
      await settleLive(tester);
      await tester.enterText(
        find.byKey(const Key('transcript-query')),
        work == 'streaming' ? 'SIL' : 'SILENT',
      );
      await settleLive(tester);
      expect(find.text('0/0'), findsOneWidget, reason: 'work=$work');
      await unmountLive(tester);
    });
  }

  testWidgets('find still matches ordinary text (ping control)', (
    tester,
  ) async {
    final reply = NgAssistantItem('2', open: false)
      ..text = '[SILENT]'
      ..tools.add(NgTool(id: 't1', name: 'web_search'));
    await show(tester, reply);
    await tester.tap(find.byTooltip('Find in transcript'));
    await settleLive(tester);
    await tester.enterText(find.byKey(const Key('transcript-query')), 'ping');
    await settleLive(tester);
    expect(find.text('1/1'), findsOneWidget);
    await unmountLive(tester);
  });

  testWidgets("find matches '[SILENT] done' as ordinary text", (tester) async {
    final reply = NgAssistantItem('2', open: false)..text = '[SILENT] done';
    await show(tester, reply);
    await tester.tap(find.byTooltip('Find in transcript'));
    await settleLive(tester);
    await tester.enterText(find.byKey(const Key('transcript-query')), 'SILENT');
    await settleLive(tester);
    expect(find.text('1/1'), findsOneWidget);
    await unmountLive(tester);
  });
}
