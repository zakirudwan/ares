import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/settings/settings_browser.dart';
import 'package:hermes_android/nextgen/chat_toolbar_selection.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/parallel_workspace_fixture.dart';
import 'support/pump_chat_updates.dart';
import 'support/settings_fixture.dart';

const _history = ValueKey('session-history');

Future<SharedPreferences> _pumpChat(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final prefs = await SharedPreferences.getInstance();
  final fixture = ParallelFixture();
  final gateway = ParallelFixtureGateway(fixture);
  final chat = NgChatController(gateway);
  addTearDown(() {
    chat.dispose();
    gateway.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
      home: NgScope(
        connManager: ConnectionManager(prefs),
        gateway: gateway,
        connections: [fixture.connection],
        switchTo: (_) async {},
        addGateway: () async {},
        signOut: (_) async {},
        reload: () async {},
        signInAgain: () async {},
        child: NgChatView(chat: chat, onOpenSidebar: () {}, onNewChat: () {}),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return prefs;
}

double _titleWidth(WidgetTester tester) {
  final appBar = tester.widget<AppBar>(find.byType(AppBar));
  return tester.getSize(find.byWidget(appBar.title!)).width;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockChatImageRecovery);

  test(
    'defaults: customisable on and title shown when nothing is stored',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(NextGenPreferences.chatToolbarCustomisable(prefs), isTrue);
      expect(NextGenPreferences.chatToolbarShowTitle(prefs), isTrue);
      final model = NgChatToolbarSelection(prefs);
      expect(model.customisable, isTrue);
      expect(model.showTitle, isTrue);
      expect(model.effective, isEmpty);
      expect(model.reservedTitleWidth, NgChatToolbarSelection.titleReserve);
    },
  );

  test('stored switches are read back by a fresh model (restart)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final model = NgChatToolbarSelection(prefs);
    expect(await model.setCustomisable(false), isTrue);
    expect(await model.setShowTitle(false), isTrue);
    expect(prefs.getBool(NextGenPreferences.chatToolbarCustomisableKey), false);
    expect(prefs.getBool(NextGenPreferences.chatToolbarShowTitleKey), false);
    final reloaded = NgChatToolbarSelection(prefs);
    expect(reloaded.customisable, isFalse);
    expect(reloaded.showTitle, isFalse);
    expect(reloaded.effective, NgChatToolbarAction.ordered.toSet());
    expect(reloaded.reservedTitleWidth, 0);
  });

  test(
    'turning customisation off keeps the user selection for later',
    () async {
      SharedPreferences.setMockInitialValues({
        NextGenPreferences.chatToolbarActionsKey: ['history'],
      });
      final prefs = await SharedPreferences.getInstance();
      final model = NgChatToolbarSelection(prefs);
      await model.setCustomisable(false);
      expect(model.effective, NgChatToolbarAction.ordered.toSet());
      await model.setCustomisable(true);
      expect(model.effective, {'history'});
      expect(prefs.getStringList(NextGenPreferences.chatToolbarActionsKey), [
        'history',
      ]);
    },
  );
}
