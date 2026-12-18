// Accessibility coverage for Bubbles + @-picker seam
// (spec: docs/hermes-bubbles-mention-picker-a11y.md). WCAG:
// name/role/value (4.1.2), status messages (4.1.3), touch targets
// >=48dp (2.5.5), resize text (1.4.4), single-pointer alternative
// for long-press copy (2.5.1). Mention stays insert-only; [SILENT]
// suppression is covered by nextgen_silent_reply_wiring_test.
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/widgets/composer_reference_assist.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/voice_live_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<TextEditingController> pumpPicker(
    WidgetTester tester, {
    required String text,
    List<String> mentionNames = const [],
    double textScale = 1.0,
  }) async {
    final controller = TextEditingController(text: text)
      ..selection = TextSelection.collapsed(offset: text.length);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ComposerReferenceAssist(
            controller: controller,
            mentionNames: mentionNames,
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('mention row is a labelled agent button >=48dp and '
      'tap only inserts', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = await pumpPicker(
      tester,
      text: '@al',
      mentionNames: const ['alpha', 'beta'],
    );

    final row = find.bySemanticsLabel('@alpha, Agent');
    expect(row, findsOneWidget);
    expect(
      tester.getSize(find.byType(ListTile).first).height,
      greaterThanOrEqualTo(48),
    );
    final node = tester.getSemantics(row);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    await tester.tap(row);
    await tester.pump();
    // Insert-only: the composer text gains the mention, nothing sent.
    expect(controller.text, '@alpha ');
    handle.dispose();
  });

  testWidgets('reference chip delete names its target', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPicker(tester, text: '@diff ');

    expect(find.byType(InputChip), findsOneWidget);
    expect(find.byTooltip('Remove reference · @diff'), findsOneWidget);
    // Padded tap target: the chip semantics rect reaches 48dp tall
    // even though the visual chip is shorter (WCAG 2.5.5).
    final node = tester.getSemantics(find.byType(InputChip));
    expect(node.rect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('picker at textScaler 2.0 narrow: no overflow, '
      'rows stay >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpPicker(
      tester,
      text: '@',
      mentionNames: const ['alpha'],
      textScale: 2.0,
    );

    expect(tester.takeException(), isNull);
    final tiles = find.byType(ListTile);
    expect(tiles, findsWidgets);
    for (var i = 0; i < tiles.evaluate().length; i++) {
      expect(tester.getSize(tiles.at(i)).height, greaterThanOrEqualTo(48));
    }
    expect(find.bySemanticsLabel('@alpha, Agent'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('bubbles: working status and error notice are live '
      'regions, user bubble copy is a semantics action', (tester) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({'verbose_mode': false});
    String? clipboard;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final gateway = HarnessGateway(harnessNextGenConnection());
    final chat = NgChatController(gateway, sessionId: 'stored')
      ..runtimeId = 'stored'
      ..running = true
      ..loadingOlder = true;
    chat.items.addAll([
      NgUserItem('1', 'ping copy me'),
      NgNoticeItem('2', 'Boom notice', error: true),
      NgUserItem('3', 'still sending')..pending = true,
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
            ),
          ),
        ),
      ),
    );
    await settleLive(tester);

    // Working status: one live node, no unnamed spinner node.
    final working = find.bySemanticsLabel('Working');
    expect(working, findsOneWidget);
    expect(tester.getSemantics(working).flagsCollection.isLiveRegion, isTrue);

    // Loading older history: busy spinner carries a name.
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);

    // Error notice announces itself; colour is not the only signal.
    final notice = find.bySemanticsLabel('Boom notice');
    expect(notice, findsOneWidget);
    expect(tester.getSemantics(notice).flagsCollection.isLiveRegion, isTrue);

    // User bubble: copy via semantics long-press, hinted.
    final bubble = find.textContaining('ping copy me');
    expect(bubble, findsWidgets);
    final node = tester.getSemantics(bubble.first);
    expect(node.hint, contains('Copy message'));
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      node.id,
      SemanticsAction.longPress,
    );
    await tester.pump();
    expect(clipboard, 'ping copy me');
    // A confirmed bubble carries no pending value/caption.
    expect(node.value, isEmpty);

    // Pending is not opacity-only: visible caption plus the same
    // status as the bubble node's semantics value, merged with
    // the copy hint (WCAG 1.4.1/4.1.2).
    expect(find.byKey(const ValueKey('ng-user-pending')), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    final pendingNode = tester.getSemantics(
      find.textContaining('still sending').first,
    );
    expect(pendingNode.value, 'Pending');
    expect(pendingNode.hint, contains('Copy message'));
    expect(
      pendingNode.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );

    await unmountLive(tester);
    handle.dispose();
  });
}
