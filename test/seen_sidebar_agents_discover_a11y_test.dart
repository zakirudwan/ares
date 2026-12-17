// Accessibility coverage for the seen-store sidebar seam + Agents
// tabs (spec: docs/hermes-bubbles-pending-seen-agents-discover-
// a11y.md). WCAG: reading order/grouping (1.3.1), colour not the
// only signal (1.4.1), touch targets >=48dp (2.5.5), name/role/
// value incl. selected (4.1.2), status messages (4.1.3).
// Seen-store decisions themselves are covered by
// nextgen_unread_test; this file only proves how they are read.
import 'dart:ui' show PointerDeviceKind, SemanticsAction, Tristate;

import 'package:flutter/semantics.dart' show SemanticsNode;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bots_review_fixture.dart';

Session _row(
  String id,
  double lastActive, {
  String title = '',
  bool active = false,
}) => Session(
  id: id,
  title: title.isEmpty ? 'Chat $id' : title,
  model: 'm',
  source: 'desktop',
  messageCount: 2,
  isActive: active,
  preview: '',
  startedAt: 1000,
  lastActive: lastActive,
);

/// The merged semantics node whose label contains [text], read from
/// the real semantics tree (getSemantics on a merged descendant
/// returns an ancestor shell, not the merged node).
SemanticsNode _nodeWithLabel(WidgetTester tester, String text) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  SemanticsNode? found;
  void walk(SemanticsNode node) {
    if (found != null) return;
    if (node.label.contains(text)) {
      found = node;
      return;
    }
    node.visitChildren((child) {
      walk(child);
      return found == null;
    });
  }

  walk(root);
  expect(found, isNotNull, reason: 'no semantics node labelled $text');
  return found!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('seen-store tiles: one merged node, selected announced, '
      'running read chat named, >=48dp, long-press menu action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    SharedPreferences.setMockInitialValues({
      'nextgen.seen_chats.c1':
          '{"since": ${now - 3600}, "chats": '
          '{"read": $now, "run": $now, "open": $now}}',
    });
    final prefs = await SharedPreferences.getInstance();
    final conn = SavedConnection(
      id: 'c1',
      label: 'Home',
      host: '10.0.0.5',
      port: 9119,
      apiKey: 'k',
      desktopGatewayUrl: 'http://10.0.0.5:9119',
      singleLogin: true,
      signInMethod: 'none',
    );
    final gateway = NextGenGateway(conn);
    addTearDown(gateway.dispose);
    late NgSessionsModel model;
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: NgScope(
          connManager: ConnectionManager(prefs),
          gateway: gateway,
          connections: [conn],
          switchTo: (_) async {},
          addGateway: () async {},
          signOut: (_) async {},
          reload: () async {},
          signInAgain: () async {},
          child: Builder(
            builder: (context) {
              model = NgSessionsModel(NgScope.of(context))
                ..sessions = [
                  _row('new', now - 10, title: 'Has news'),
                  _row('run', now - 20, title: 'Running read', active: true),
                  _row('open', now - 5, title: 'On screen'),
                ]
                ..currentId = 'open';
              return Scaffold(
                body: NgSessionsSidebar(
                  model: model,
                  currentSessionId: 'open',
                  onOpen: (s) => opened.add(s.id),
                  onNewChat: () {},
                  onDestination: (_) {},
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    // Unread (seen-store finished): title + status in ONE node,
    // a button with tap + long-press actions, >=48dp tall.
    final unread = find.byKey(const ValueKey('ng-session-new-finished'));
    expect(unread, findsOneWidget);
    expect(tester.getSize(unread).height, greaterThanOrEqualTo(48));
    final unreadNode = _nodeWithLabel(tester, 'Has news');
    expect(unreadNode.label, contains('Has news'));
    expect(unreadNode.label, contains('Finished, unread reply'));
    expect(unreadNode.flagsCollection.isButton, isTrue);
    expect(
      unreadNode.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(
      unreadNode.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    expect(unreadNode.flagsCollection.isSelected, Tristate.isFalse);

    // Open chat: selected is announced, not colour/weight only.
    final openNode = _nodeWithLabel(tester, 'On screen');
    expect(openNode.label, contains('On screen'));
    expect(openNode.flagsCollection.isSelected, Tristate.isTrue);

    // Active but already read: "Running" reaches the label even
    // though there is no unread dot.
    final runNode = _nodeWithLabel(tester, 'Running read');
    expect(runNode.label, contains('Running read'));
    expect(runNode.label, contains('Running'));
    expect(runNode.label, isNot(contains('unread')));

    // Semantics long-press opens the same actions menu as touch.
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      unreadNode.id,
      SemanticsAction.longPress,
    );
    // No pumpAndSettle: the running tile's spinner never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mark as read'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, isEmpty);

    // Hover reveals the ... button at a full 48dp target.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Has news')));
    await tester.pump();
    final more = find.byKey(const ValueKey('ng-session-more-new'));
    expect(more, findsOneWidget);
    // Visual button is 28dp; its padded tap/semantics target
    // reaches 48dp without moving the title.
    final moreRect = tester.getSemantics(more).rect;
    expect(moreRect.width, greaterThanOrEqualTo(48));
    expect(moreRect.height, greaterThanOrEqualTo(48));
    expect(find.byTooltip('Chat actions'), findsWidgets);

    model.dispose();
    handle.dispose();
  });

  testWidgets('agents tabs are >=48dp labelled segments', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final owner = botsReviewOwner(BotsReviewGateway());
    addTearDown(owner.close);

    await tester.pumpWidget(botsReviewApp(owner));
    await botsShown(tester, find.text('WorkBot'));

    final tabs = find.byKey(const Key('bots-tabs'));
    expect(tabs, findsOneWidget);
    expect(tester.getSize(tabs).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Roster'), findsWidgets);
    final roster = tester.getSemantics(find.bySemanticsLabel('Roster').first);
    expect(roster.flagsCollection.isSelected, Tristate.isTrue);
    handle.dispose();
  });
}
