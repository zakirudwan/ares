// "Show chats that need you first" (PR #478): the sidebar order and reason
// line from that PR sit behind a switch that is off by default.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/settings/settings_browser.dart';
import 'package:hermes_android/core/widgets/session_organisation.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/sidebar_attention_first_setting.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart';
import 'package:hermes_android/nextgen/ui/sidebar_attention_first_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _en = lookupAppLocalizations(const Locale('en'));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextGenSidebarAttentionFirst.value = false;
  });
  tearDown(() => nextGenSidebarAttentionFirst.value = false);

  testWidgets('switch row toggles the preference and search finds it', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final item = ngSidebarAttentionFirstSettingsItem(prefs);
    expect(item.category, SettingsCategory.chat);
    Widget host(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
      home: Scaffold(body: child),
    );
    await tester.pumpWidget(host(SettingsBrowser(items: [item])));
    for (final query in ['need you first', 'approval needed']) {
      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        query,
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey('settings-result-ng.chat.sidebarAttentionFirst'),
        ),
        findsOneWidget,
        reason: query,
      );
    }
    await tester.pumpWidget(
      host(Builder(builder: (context) => item.builder(context))),
    );
    final tile = find.byKey(
      const ValueKey('ng-sidebar-attention-first-setting'),
    );
    expect(find.text(_en.ng_sidebar_attention_first_title), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pump();
    expect(nextGenSidebarAttentionFirst.value, isTrue);
    expect(prefs.getBool(ngSidebarAttentionFirstKey), isTrue);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pump();
    expect(nextGenSidebarAttentionFirst.value, isFalse);
    expect(prefs.getBool(ngSidebarAttentionFirstKey), isFalse);
  });

  test('partition: OFF order identical, ON waiting first stable', () {
    final rows = ['a', 'w1', 'b', 'w2', 'c'];
    bool waiting(String r) => r.startsWith('w');
    expect(ngAttentionFirstPartition(rows, waiting, enabled: false), [
      'a',
      'w1',
      'b',
      'w2',
      'c',
    ]);
    expect(ngAttentionFirstPartition(rows, waiting, enabled: true), [
      'w1',
      'w2',
      'a',
      'b',
      'c',
    ]);
    expect(
      ngAttentionFirstPartition(<String>[], waiting, enabled: true),
      isEmpty,
    );
  });

  test('preferences load: absent/non-bool OFF, stored true ON', () async {
    SharedPreferences.setMockInitialValues({});
    var prefs = await SharedPreferences.getInstance();
    NextGenPreferences.load(prefs);
    expect(nextGenSidebarAttentionFirst.value, isFalse);
    SharedPreferences.setMockInitialValues({ngSidebarAttentionFirstKey: 'yes'});
    prefs = await SharedPreferences.getInstance();
    NextGenPreferences.load(prefs);
    expect(nextGenSidebarAttentionFirst.value, isFalse);
    SharedPreferences.setMockInitialValues({ngSidebarAttentionFirstKey: true});
    prefs = await SharedPreferences.getInstance();
    NextGenPreferences.load(prefs);
    expect(nextGenSidebarAttentionFirst.value, isTrue);
  });

  testWidgets('sidebar gate flag&&recent, pinned above, reason rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    final conn = SavedConnection(
      id: 'c1',
      label: 'Home',
      host: '10.0.0.5',
      port: 9119,
      apiKey: '',
      desktopGatewayUrl: 'http://10.0.0.5:9119',
      singleLogin: true,
      signInMethod: 'none',
    );
    final gateway = NextGenGateway(conn);
    addTearDown(gateway.dispose);
    gateway.openRequests['r-approval'] = NgServerRequest(
      GatewayServerRequest.forTesting(
        id: 'r-approval',
        method: 'approval',
        params: {'session_id': 'waiting-approval', 'command': 'ls'},
      ),
    );
    gateway.openRequests['r-input'] = NgServerRequest(
      GatewayServerRequest.forTesting(
        id: 'r-input',
        method: 'clarify',
        params: {
          'session_id': 'waiting-input',
          'questions': [
            {'qid': 'q1', 'question': 'Pick?'},
          ],
        },
      ),
    );
    Session row(String id, String title, double at, {bool pinned = false}) =>
        Session(
          id: id,
          title: title,
          model: 'm',
          source: 'desktop',
          messageCount: 2,
          isActive: false,
          preview: '',
          startedAt: at,
          lastActive: at,
          pinned: pinned,
        );
    final model =
        NgSessionsModel(
            NgScope(
              connManager: ConnectionManager(prefs),
              gateway: gateway,
              connections: [conn],
              switchTo: (_) async {},
              addGateway: () async {},
              signOut: (_) async {},
              reload: () async {},
              signInAgain: () async {},
              child: const SizedBox(),
            ),
          )
          ..sessions = [
            row('plain', 'Plain chat', 4000),
            row('pinned', 'Pinned chat', 3500, pinned: true),
            row('waiting-approval', 'Approval chat', 2000),
            row('waiting-input', 'Input chat', 1000),
          ];
    Widget host() => MaterialApp(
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
        child: Scaffold(
          body: NgSessionsSidebar(
            model: model,
            currentSessionId: null,
            onOpen: (_) {},
            onNewChat: () {},
            onDestination: (_) {},
          ),
        ),
      ),
    );
    double dy(String title) => tester.getTopLeft(find.text(title)).dy;

    // Flag OFF (default): recent order, pinned above, no reason rows.
    await tester.pumpWidget(host());
    await tester.pump();
    expect(dy('Pinned chat'), lessThan(dy('Plain chat')));
    expect(dy('Plain chat'), lessThan(dy('Approval chat')));
    expect(dy('Approval chat'), lessThan(dy('Input chat')));
    expect(
      find.byKey(const ValueKey('ng-session-waiting-approval-reason')),
      findsNothing,
    );

    // Flag ON + recent sort: waiting rows lift above plain, pinned
    // stay above everything, reason rows name approval vs input.
    nextGenSidebarAttentionFirst.value = true;
    await tester.pump();
    expect(dy('Pinned chat'), lessThan(dy('Approval chat')));
    expect(dy('Approval chat'), lessThan(dy('Input chat')));
    expect(dy('Input chat'), lessThan(dy('Plain chat')));
    final approvalReason = tester.widget<Text>(
      find.byKey(const ValueKey('ng-session-waiting-approval-reason')),
    );
    expect(approvalReason.data, _en.approval_needed);
    final inputReason = tester.widget<Text>(
      find.byKey(const ValueKey('ng-session-waiting-input-reason')),
    );
    expect(inputReason.data, _en.input_needed);

    // Flag ON + explicit non-recent sort: gate closes, order literal.
    model.sort = SessionSort.created;
    await tester.pumpWidget(host());
    await tester.pump();
    expect(dy('Plain chat'), lessThan(dy('Approval chat')));
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
}
