// Accessibility coverage for the model choice sheet, the
// scheduled (cron) page and the capability pages (spec:
// docs/hermes-model-cron-capability-a11y.md). WCAG: grouping
// (1.3.1), colour not the only signal (1.4.1), touch targets
// >=48dp (2.5.5), name/role/value incl. selected/header
// (4.1.2), status messages (4.1.3). Behaviour itself is
// covered by nextgen_model_wheel_test, nextgen_cron_page_fill_
// test and capability_review_blockers_test; this file only
// proves how the surfaces are read with assistive tech.
// Surfaces a light fixture cannot reach (classic model sheet
// and wheel need a chat controller + inventory, job detail,
// new-job sheet, other capability tabs) follow the same
// patterns proven here and in earlier a11y batches.
import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/capabilities/capability_pages.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/model_catalog.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/model_choice_sheet.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/scheduled_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The semantics node whose label contains [text], read from
/// the real semantics tree.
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

  testWidgets('choice sheet: header title, current tile selected, '
      'tiles + effort chips >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const catalog = NgModelCatalog([
      NgCatalogProvider(
        slug: 'anthropic',
        name: 'Anthropic',
        models: [
          NgCatalogModel(id: 'claude-sonnet-4-5'),
          NgCatalogModel(id: 'claude-haiku-4-5'),
        ],
        totalModels: 2,
        gatewayOnly: false,
      ),
    ]);
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showNgModelChoice(
              context,
              catalog: catalog,
              title: 'Default model',
              selectedProvider: 'anthropic',
              selectedModel: 'claude-sonnet-4-5',
              offerDefault: true,
              offerEffort: true,
              effort: 'high',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final title = _nodeWithLabel(tester, 'Default model');
    expect(title.flagsCollection.isHeader, isTrue);

    final current = _nodeWithLabel(tester, 'claude-sonnet-4-5');
    expect(current.flagsCollection.isSelected, Tristate.isTrue);
    expect(current.rect.height, greaterThanOrEqualTo(48));

    final other = _nodeWithLabel(tester, 'claude-haiku-4-5');
    expect(other.flagsCollection.isSelected, Tristate.isFalse);
    expect(other.flagsCollection.isButton, isTrue);
    expect(other.rect.height, greaterThanOrEqualTo(48));

    // Effort chips sit in a >=48dp row.
    final chip = find.byKey(const ValueKey('ng-choice-effort-default'));
    expect(chip, findsOneWidget);
    expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));

    handle.dispose();
  });

  testWidgets('scheduled: job card one button node naming job, '
      'status and schedule, >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final conn = SavedConnection(
      id: 'c1',
      label: 'Home',
      host: '10.0.0.5',
      port: 9119,
      apiKey: 'test-key',
      desktopGatewayUrl: 'http://10.0.0.5:9119',
      singleLogin: true,
      signInMethod: 'none',
    );
    final dashboard = DashboardClient(
      host: 'dashboard.invalid',
      proxied: true,
      httpClient: MockClient((request) async {
        if (request.url.path.contains('cron/jobs')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'job-1',
                'name': 'Morning digest',
                'prompt': 'Summarise',
                'schedule_display': 'every day at 07:00',
                'enabled': true,
                'state': 'scheduled',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(dashboard.close);
    final gateway = NextGenGateway(conn, dashboard: dashboard);
    addTearDown(gateway.dispose);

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
          child: NgScheduledPage(onOpenSession: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = _nodeWithLabel(tester, 'Morning digest');
    expect(card.label, contains('Active'));
    expect(card.label, contains('every day at 07:00'));
    expect(card.flagsCollection.isButton, isTrue);
    expect(card.rect.height, greaterThanOrEqualTo(48));

    handle.dispose();
  });

  testWidgets('capability skills: switch named for its skill, '
      'icon actions name the skill', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final admin = CapabilityAdmin(
      rest: (method, path, {query, body, timeout}) async {
        if (path == 'learning/node') {
          return const CapabilityResponse(
            200,
            '{"ok":true,"content":"skill body"}',
          );
        }
        if (path == 'skills') {
          return const CapabilityResponse(
            200,
            '[{"name":"alpha-skill","description":"Does things",'
            '"enabled":true,"locked":false,"provenance":"agent"}]',
          );
        }
        return const CapabilityResponse(200, '{"ok":true}');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CapabilityAdminScreen(admin: admin),
      ),
    );
    await tester.pumpAndSettle();

    // The switch node itself carries the skill name + toggled.
    final switchNode = tester.getSemantics(
      find.byKey(const Key('skill-enable-alpha-skill')),
    );
    expect(switchNode.label, contains('alpha-skill'));
    expect(switchNode.flagsCollection.isToggled, Tristate.isTrue);

    // Icon actions name the skill they act on.
    expect(find.byTooltip('Edit · alpha-skill'), findsOneWidget);
    final lock = tester.widget<IconButton>(
      find.byKey(const Key('skill-lock-alpha-skill')),
    );
    expect(lock.tooltip, contains('alpha-skill'));

    // Skill editor dialog (real site): field node named once,
    // filled and emptied, >=48dp.
    await tester.tap(find.byTooltip('Edit · alpha-skill'));
    await tester.pumpAndSettle();
    final editor = find.byKey(const Key('skill-editor'));
    expect(editor, findsOneWidget);
    var editorNode = tester.getSemantics(editor);
    expect(editorNode.label, 'Edit alpha-skill');
    expect(editorNode.value, 'skill body');
    expect(editorNode.flagsCollection.isTextField, isTrue);
    expect(editorNode.rect.height, greaterThanOrEqualTo(48));
    await tester.enterText(editor, '');
    await tester.pump();
    editorNode = tester.getSemantics(editor);
    expect(editorNode.label, 'Edit alpha-skill');
    expect(editorNode.value, isEmpty);
    await tester.enterText(editor, 'new body');
    await tester.pump();
    editorNode = tester.getSemantics(editor);
    expect(editorNode.label, 'Edit alpha-skill');
    expect(editorNode.value, 'new body');

    handle.dispose();
  });
}
