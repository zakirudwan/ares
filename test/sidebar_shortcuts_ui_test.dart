// Integrate11 dormant sidebar shortcuts UI (Ares v5.5.2 verbatim,
// no caller wired): destination mapping for every shortcut, parked
// automotive behaviour, picker swap/reset persistence, and the
// setting row's semantics/tap target. The upstream setting test is
// restored verbatim in sidebar_shortcuts_setting_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/sidebar_shortcuts.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart'
    show NgDestination;
import 'package:hermes_android/nextgen/ui/sidebar_shortcuts_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextGenSidebarShortcuts.value = ngDefaultSidebarShortcuts;
  });
  tearDown(() => nextGenSidebarShortcuts.value = ngDefaultSidebarShortcuts);

  test('every shortcut maps to its destination with a label', () {
    const expected = {
      NgSidebarShortcut.scheduled: NgDestination.scheduled,
      NgSidebarShortcut.insights: NgDestination.insights,
      NgSidebarShortcut.capabilities: NgDestination.capabilities,
      NgSidebarShortcut.discover: NgDestination.discover,
      NgSidebarShortcut.agents: NgDestination.agents,
      NgSidebarShortcut.kanban: NgDestination.kanban,
      NgSidebarShortcut.projects: NgDestination.projects,
      NgSidebarShortcut.archived: NgDestination.archived,
      NgSidebarShortcut.memory: NgDestination.memory,
      NgSidebarShortcut.skills: NgDestination.skills,
      NgSidebarShortcut.models: NgDestination.models,
    };
    expect(expected.keys, containsAll(NgSidebarShortcut.values));
    for (final entry in expected.entries) {
      final info = sidebarShortcutInfo(entry.key);
      expect(info.destination, entry.value, reason: '${entry.key}');
      expect(info.label, isNotEmpty, reason: '${entry.key}');
    }
    expect(
      sidebarShortcutInfo(NgSidebarShortcut.agents).label,
      'Agents',
      reason: 'ng_agents l10n adopted in integrate11',
    );
  });

  test('parked automotive swaps discover for agents and hides it', () {
    expect(
      effectiveSidebarShortcut(
        NgSidebarShortcut.discover,
        parkedAutomotive: true,
      ),
      NgSidebarShortcut.agents,
    );
    expect(
      effectiveSidebarShortcut(
        NgSidebarShortcut.discover,
        parkedAutomotive: false,
      ),
      NgSidebarShortcut.discover,
    );
    expect(
      effectiveSidebarShortcut(
        NgSidebarShortcut.kanban,
        parkedAutomotive: true,
      ),
      NgSidebarShortcut.kanban,
    );
    expect(
      offeredSidebarShortcuts(parkedAutomotive: true),
      isNot(contains(NgSidebarShortcut.discover)),
    );
    expect(
      offeredSidebarShortcuts(parkedAutomotive: false),
      NgSidebarShortcut.values,
    );
  });

  testWidgets('picker choice swaps with the tile holding it, persists', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showSidebarShortcutPicker(
              context,
              prefs: prefs,
              slot: 0,
              parkedAutomotive: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Default tiles: scheduled, insights, capabilities, discover.
    // Choosing insights for slot 0 swaps it with scheduled.
    await tester.tap(
      find.byKey(const ValueKey('ng-sidebar-shortcut-choice-insights')),
    );
    await tester.pumpAndSettle();
    expect(nextGenSidebarShortcuts.value, [
      NgSidebarShortcut.insights,
      NgSidebarShortcut.scheduled,
      NgSidebarShortcut.capabilities,
      NgSidebarShortcut.discover,
    ]);
    expect(
      readSidebarShortcuts(prefs),
      nextGenSidebarShortcuts.value,
      reason: 'swap persisted',
    );
  });

  testWidgets('picker reset restores defaults; parked hides discover', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    nextGenSidebarShortcuts.value = const [
      NgSidebarShortcut.kanban,
      NgSidebarShortcut.memory,
      NgSidebarShortcut.skills,
      NgSidebarShortcut.models,
    ];
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showSidebarShortcutPicker(
              context,
              prefs: prefs,
              slot: 0,
              parkedAutomotive: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ng-sidebar-shortcut-choice-discover')),
      findsNothing,
      reason: 'parked automotive never offers discover',
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ng-sidebar-shortcut-reset')),
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('ng-sidebar-shortcut-picker')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('ng-sidebar-shortcut-reset')));
    await tester.pumpAndSettle();
    expect(nextGenSidebarShortcuts.value, ngDefaultSidebarShortcuts);
    expect(readSidebarShortcuts(prefs), ngDefaultSidebarShortcuts);
  });

  testWidgets('setting row: label semantics and 48dp tap target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      _host(NgSidebarShortcutsSetting(prefs: prefs, parkedAutomotive: false)),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('ng-sidebar-shortcuts-setting'));
    expect(tile, findsOneWidget);
    expect(tester.getRect(tile).height, greaterThanOrEqualTo(48));
    final node = tester.getSemantics(tile);
    expect(node.label, contains('Sidebar shortcuts'));
    handle.dispose();
  });
}
