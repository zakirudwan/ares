// Accessibility coverage for the session dock, NextGen settings and
// the connect screen (spec:
// docs/hermes-session-dock-settings-connect-a11y.md). WCAG: reading
// order/grouping (1.3.1), colour not the only signal (1.4.1), touch
// targets >=48dp (2.5.5), name/role/value incl. selected/expanded/
// header (4.1.2), status messages (4.1.3). Behaviour itself is
// covered by nextgen_session_dock_test, nextgen_profile_step_back_
// test and nextgen_settings_tailnet_card_test; this file only
// proves how the surfaces are read and operated with assistive
// tech. Surfaces a light fixture cannot reach (control sheet,
// connection-check stages, local-background switch, sign-in
// visibility/errors, probe/discovery/guide) follow the same
// patterns proven here and in earlier a11y batches.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/settings/settings_browser.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/session_control.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/connect_screen.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/session_dock.dart';
import 'package:hermes_android/nextgen/ui/settings_page.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The semantics node whose label contains [text], read from the
/// real semantics tree.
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

SavedConnection _conn(String id, String label) => SavedConnection(
  id: id,
  label: label,
  host: '10.0.0.5',
  port: 9119,
  apiKey: 'k',
  desktopGatewayUrl: 'http://10.0.0.5:9119',
  singleLogin: true,
  signInMethod: 'none',
);

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('dock: section rows one button node naming section + '
      'detail, >=48dp; todo/subagent status named; stop + Manage '
      '>=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final control = NgSessionControl.parse({
      'goal': {
        'title': 'Ship the release',
        'status': 'active',
        'turns_used': 4,
        'max_turns': 20,
      },
    })!;
    final todos = NgTodoList.parse({
      'revision': 1,
      'todos': [
        {'id': '1', 'content': 'Build', 'status': 'completed'},
        {'id': '2', 'content': 'Test', 'status': 'in_progress'},
        {'id': '3', 'content': 'Ship', 'status': 'pending'},
      ],
    })!;
    final agents = <NgSubagent>[];
    ngApplySubagentEvent(agents, 'subagent.tool', {
      'subagent_id': 'b',
      'goal': 'Fix the build',
      'tool_name': 'terminal',
      'tool_preview': 'make',
      'tool_count': 3,
    });

    await tester.pumpWidget(
      _host(
        Align(
          alignment: Alignment.bottomCenter,
          child: NgDock(
            control: control,
            todos: todos,
            todosLive: true,
            subagents: agents,
            onOpenControl: () {},
            onStopSubagent: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();

    // Section row: show/hide + section label + detail in one button
    // node, expanded state, >=48dp tall.
    final tasks = _nodeWithLabel(tester, 'Show tasks');
    expect(tasks.label, contains('Tasks 1/3'));
    expect(tasks.label, contains('Test'));
    expect(tasks.flagsCollection.isButton, isTrue);
    expect(tasks.flagsCollection.isExpanded, Tristate.isFalse);
    expect(tasks.rect.height, greaterThanOrEqualTo(48));

    final goal = _nodeWithLabel(tester, 'Open goal and automation');
    expect(goal.label, contains('Ship the release'));
    expect(goal.rect.height, greaterThanOrEqualTo(48));

    // Open tasks: each step names its status.
    await tester.tap(find.byKey(const ValueKey('ng-dock-tasks')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_nodeWithLabel(tester, 'Done · Build').label, 'Done · Build');
    expect(_nodeWithLabel(tester, 'Running · Test').label, 'Running · Test');
    expect(_nodeWithLabel(tester, 'Pending · Ship').label, 'Pending · Ship');
    final openTasks = _nodeWithLabel(tester, 'Hide tasks');
    expect(openTasks.flagsCollection.isExpanded, Tristate.isTrue);

    // Open subagents: goal + status + activity in one node; the stop
    // button names its subagent and is >=48dp.
    await tester.ensureVisible(find.byKey(const ValueKey('ng-dock-subagents')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('ng-dock-subagents')));
    await tester.pump(const Duration(milliseconds: 300));
    final agent = _nodeWithLabel(tester, 'Fix the build · Running');
    expect(agent.label, contains('Running'));
    expect(agent.label, contains('terminal: make'));
    final stop = tester.getSemantics(
      find.byTooltip('Stop subagent · Fix the build'),
    );
    expect(stop.rect.width, greaterThanOrEqualTo(48));
    expect(stop.rect.height, greaterThanOrEqualTo(48));

    // Manage is a >=48dp target.
    await tester.ensureVisible(find.byKey(const ValueKey('ng-dock-goal')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('ng-dock-goal')));
    await tester.pump(const Duration(milliseconds: 300));
    final manage = tester.getSemantics(
      find.byKey(const ValueKey('ng-dock-manage')),
    );
    expect(manage.rect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('shared: NgRow one button node >=48dp, trailing keeps '
      'its own action; NgPill expanded announced', (tester) async {
    final handle = tester.ensureSemantics();
    var rowTaps = 0;
    var trailingTaps = 0;
    var pillTaps = 0;
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            NgRow(
              icon: Icons.chat_bubble_outline,
              title: 'Archived chat',
              subtitle: 'Yesterday',
              trailing: TextButton(
                onPressed: () => trailingTaps++,
                child: const Text('Restore'),
              ),
              onTap: () => rowTaps++,
            ),
            const NgRow(title: 'Plain row', subtitle: 'No action'),
            NgPill(
              'Behind Cloudflare Access?',
              expanded: false,
              onTap: () => pillTaps++,
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    final row = _nodeWithLabel(tester, 'Archived chat');
    expect(row.label, 'Archived chat · Yesterday');
    expect(row.flagsCollection.isButton, isTrue);
    expect(row.rect.height, greaterThanOrEqualTo(48));
    // Trailing button is its own node and still works.
    expect(_nodeWithLabel(tester, 'Restore').flagsCollection.isButton, isTrue);
    await tester.tap(find.text('Restore'));
    expect(trailingTaps, 1);
    expect(rowTaps, 0);

    final plain = _nodeWithLabel(tester, 'Plain row');
    expect(plain.label, 'Plain row · No action');
    expect(plain.flagsCollection.isButton, isFalse);
    expect(plain.rect.height, greaterThanOrEqualTo(48));

    final pill = _nodeWithLabel(tester, 'Behind Cloudflare Access?');
    expect(pill.flagsCollection.isButton, isTrue);
    expect(pill.flagsCollection.isExpanded, Tristate.isFalse);
    await tester.tap(find.text('Behind Cloudflare Access?'));
    expect(pillTaps, 1);
    handle.dispose();
  });

  testWidgets('connect: close named, title header, toggle pill '
      'expanded flips, appearance accent localised >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: NgConnectScreen(
          connManager: ConnectionManager(prefs),
          onConnected: (_) {},
          firstRun: false,
          onCancel: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Close'), findsOneWidget);
    final title = _nodeWithLabel(tester, 'Add a gateway');
    expect(title.flagsCollection.isHeader, isTrue);

    final pill = _nodeWithLabel(tester, 'Behind Cloudflare Access?');
    expect(pill.flagsCollection.isExpanded, Tristate.isFalse);
    await tester.tap(find.text('Behind Cloudflare Access?'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      _nodeWithLabel(
        tester,
        'Behind Cloudflare Access?',
      ).flagsCollection.isExpanded,
      Tristate.isTrue,
    );

    // Appearance sheet (first run only shows the palette button, so
    // rebuild as first run to reach it).
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: NgConnectScreen(
          connManager: ConnectionManager(prefs),
          onConnected: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('connect-appearance-button')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final accent = tester.getSemantics(find.byTooltip('Blue'));
    expect(accent.rect.width, greaterThanOrEqualTo(48));
    expect(accent.rect.height, greaterThanOrEqualTo(48));
    expect(accent.flagsCollection.isSelected, isNot(Tristate.none));
    expect(_nodeWithLabel(tester, 'Theme').flagsCollection.isHeader, isTrue);
    expect(_nodeWithLabel(tester, 'Accent').flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('settings: saved gateway selected announced, other '
      'gateway button not selected, Add a gateway >=48dp; Theme/'
      'Accent headers', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final home = _conn('c1', 'Home');
    final office = _conn('c2', 'Office');
    final gateway = NextGenGateway(home);
    addTearDown(gateway.dispose);
    final prefs = await SharedPreferences.getInstance();

    Future<void> pumpSettings(SettingsCategory category) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: nextGenTheme(Brightness.light, NextGenLook.instance),
          home: NgScope(
            connManager: ConnectionManager(prefs),
            gateway: gateway,
            connections: [home, office],
            switchTo: (_) async {},
            addGateway: () async {},
            signOut: (_) async {},
            reload: () async {},
            signInAgain: () async {},
            child: NgSettingsPage(initialCategory: category),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    await pumpSettings(SettingsCategory.connections);
    // The connections category may open on its item list; open the
    // saved-gateways item when it is shown as a row.
    final savedRow = find.text('Saved gateways');
    if (savedRow.evaluate().isNotEmpty) {
      await tester.ensureVisible(savedRow.first);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(savedRow.first);
      await tester.pump(const Duration(milliseconds: 400));
    }

    final active = _nodeWithLabel(tester, 'In use');
    expect(active.label, contains('Home'));
    expect(active.label, contains('10.0.0.5'));
    expect(active.flagsCollection.isSelected, Tristate.isTrue);
    expect(active.flagsCollection.isButton, isFalse);
    final other = _nodeWithLabel(tester, 'Office');
    expect(other.flagsCollection.isSelected, Tristate.isFalse);
    expect(other.flagsCollection.isButton, isTrue);
    final add = _nodeWithLabel(tester, 'Add a gateway');
    expect(add.flagsCollection.isButton, isTrue);
    expect(add.rect.height, greaterThanOrEqualTo(48));

    await pumpSettings(SettingsCategory.appearance);
    final themeRow = find.text('Theme');
    if (themeRow.evaluate().isNotEmpty) {
      await tester.ensureVisible(themeRow.first);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(themeRow.first);
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(_nodeWithLabel(tester, 'Theme').flagsCollection.isHeader, isTrue);
    expect(_nodeWithLabel(tester, 'Accent').flagsCollection.isHeader, isTrue);
    handle.dispose();
  });
}
