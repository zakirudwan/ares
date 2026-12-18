// Accessibility coverage for more_page / main nav / projects
// (spec: docs/hermes-more-mainnav-projects-a11y.md). WCAG:
// grouping (1.3.1), colour not the only signal (1.4.1), touch
// targets >=48dp (2.5.5), name/role/value incl. selected
// (4.1.2), status messages (4.1.3). Behaviour itself is covered
// by projects_pane_test, nextgen_unread_test and the dashboard
// link tests; this file only proves how the surfaces are read
// with assistive tech. Surfaces a light fixture cannot reach
// (archived/config need a gateway scope, brand recent needs a
// sessions model, project detail needs a repository) follow
// the same patterns proven here and in earlier a11y batches.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/hermes_project.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/project_folder_discovery.dart';
import 'package:hermes_android/core/services/projects_gateway_client.dart';
import 'package:hermes_android/core/services/projects_repository.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/hermes_components.dart';
import 'package:hermes_android/core/widgets/pane_visibility.dart';
import 'package:hermes_android/core/widgets/projects_pane.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';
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

Widget _ngHost(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  builder: (context, child) => NgLocalizationScope(child: child!),
  home: child,
);

Map<String, dynamic> _projectJson({
  required String id,
  required String name,
  bool archived = false,
}) => {
  'id': id,
  'slug': name.toLowerCase().replaceAll(' ', '-'),
  'name': name,
  'archived': archived,
  'created_at': 1750000000,
  'folders': [
    {
      'path': '/home/test/${name.toLowerCase().replaceAll(' ', '-')}',
      'label': name,
      'is_primary': true,
      'added_at': 1750000001,
    },
  ],
};

class _StubDiscovery extends ProjectFolderDiscovery {
  @override
  Future<ProjectFolderDiscoveryResult> scan({
    required Iterable<HermesProject> registered,
  }) async => const ProjectFolderDiscoveryResult(
    status: ProjectFolderDiscoveryStatus.ready,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NextGenLook.instance
      ..themeMode = ThemeMode.dark
      ..accent = NgAccent.blue
      ..pureBlack = false
      ..glow = true;
  });

  testWidgets('NgPage title is a header; secondary button named once; '
      'section header carries count; error state is a live region', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _ngHost(
        NgPage(
          title: 'More',
          body: Column(
            children: [
              NgSecondaryButton(
                label: 'Open chats',
                icon: Icons.view_sidebar_outlined,
                onPressed: () {},
              ),
              const SectionHeader(title: 'Projects', count: 3),
              const ErrorState(
                title: 'Could not reach Hermes',
                message: 'Check the gateway',
              ),
              const EmptyState(
                icon: Icons.folder_outlined,
                title: 'No projects yet',
                message: 'Create one',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = _nodeWithLabel(tester, 'More');
    expect(title.label, 'More');
    expect(title.flagsCollection.isHeader, isTrue);

    final button = _nodeWithLabel(tester, 'Open chats');
    expect(button.flagsCollection.isButton, isTrue);
    expect(button.rect.height, greaterThanOrEqualTo(48));

    final section = _nodeWithLabel(tester, 'Projects · 3');
    expect(section.flagsCollection.isHeader, isTrue);

    final error = _nodeWithLabel(
      tester,
      'Could not reach Hermes · Check the gateway',
    );
    expect(error.flagsCollection.isLiveRegion, isTrue);

    final empty = _nodeWithLabel(tester, 'No projects yet · Create one');
    expect(empty.flagsCollection.isLiveRegion, isFalse);

    handle.dispose();
  });

  testWidgets('main nav sidebar: footer switchers are named buttons '
      '>=48dp, filter selected, clear search >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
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
    final gateway = NextGenGateway(conn);
    addTearDown(gateway.dispose);
    late NgSessionsModel model;
    await tester.pumpWidget(
      _ngHost(
        NgScope(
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
                  Session(
                    id: 's1',
                    title: 'Chat one',
                    model: 'm',
                    source: 'desktop',
                    messageCount: 2,
                    isActive: false,
                    preview: '',
                    startedAt: 1000,
                    lastActive: DateTime.now().millisecondsSinceEpoch / 1000.0,
                  ),
                ];
              return Scaffold(
                body: NgSessionsSidebar(
                  model: model,
                  currentSessionId: null,
                  onOpen: (_) {},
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

    // Gateway switcher: name + status in one button node,
    // not a colour dot plus loose texts.
    final gatewayNode = _nodeWithLabel(tester, 'Home ·');
    expect(gatewayNode.flagsCollection.isButton, isTrue);
    expect(
      gatewayNode.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(gatewayNode.rect.height, greaterThanOrEqualTo(48));

    // Destination tiles stay named buttons (regression).
    final more = _nodeWithLabel(tester, 'More');
    expect(more.flagsCollection.isButton, isTrue);
    expect(more.rect.height, greaterThanOrEqualTo(48));

    // Filter chip announces selected.
    final all = _nodeWithLabel(tester, 'All');
    expect(all.flagsCollection.isSelected, Tristate.isTrue);
    expect(all.rect.height, greaterThanOrEqualTo(48));

    // Clear-search target is a full 48dp once text is present.
    await tester.enterText(find.byKey(const Key('ng-session-search')), 'chat');
    await tester.pump();
    final clear = tester.getSemantics(find.byKey(const Key('ng-clear-search')));
    expect(clear.rect.width, greaterThanOrEqualTo(48));
    expect(clear.rect.height, greaterThanOrEqualTo(48));

    model.dispose();
    handle.dispose();
  });

  testWidgets('projects pane: active card one selected button node, '
      'menu names the project, archived card is not a button, '
      'adopt FAB >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final projects = [
      _projectJson(id: 'p1', name: 'Hermes Android'),
      _projectJson(id: 'p2', name: 'Old Project', archived: true),
    ];
    Future<Map<String, dynamic>> call(
      String method,
      Map<String, dynamic> params,
    ) async {
      Map<String, dynamic> ok(Map<String, dynamic> result) => {
        'jsonrpc': '2.0',
        'id': 1,
        'result': result,
      };
      switch (method) {
        case 'projects.list':
          return ok({'projects': projects, 'active_id': 'p1'});
        case 'projects.tree':
          return ok({
            'projects': [
              {
                'id': 'p1',
                'label': 'Hermes Android',
                'sessionCount': 2,
                'lastActive': 1750000100,
                'previewSessions': const [],
                'repos': const [],
              },
            ],
            'active_id': 'p1',
            'scoped_session_ids': const [],
          });
        default:
          return ok(const {});
      }
    }

    final repository = ProjectsRepository(
      client: ProjectsGatewayClient(call),
      preferences: await SharedPreferences.getInstance(),
      connectionId: 'gateway-a',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: hermesTheme(Brightness.dark),
        home: HermesPaneVisibility(
          active: true,
          child: ProjectsPane(
            repository: repository,
            folderDiscovery: _StubDiscovery(),
            onProjectSelected: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = _nodeWithLabel(tester, 'Hermes Android ·');
    expect(card.label, contains('/home/test/hermes-android'));
    expect(card.label, contains('Active'));
    expect(card.flagsCollection.isButton, isTrue);
    expect(card.flagsCollection.isSelected, Tristate.isTrue);
    expect(card.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(card.rect.height, greaterThanOrEqualTo(48));

    // Actions menu names its project, not a generic label.
    expect(find.byTooltip('Project actions · Hermes Android'), findsOneWidget);
    final menu = tester.getSemantics(
      find.byKey(const Key('project-actions-p1')),
    );
    expect(menu.rect.width, greaterThanOrEqualTo(48));
    expect(menu.rect.height, greaterThanOrEqualTo(48));

    // Archived card: one label node, no fake button.
    final archived = _nodeWithLabel(tester, 'Old Project ·');
    expect(archived.flagsCollection.isButton, isFalse);

    // Section headers carry their counts.
    final header = _nodeWithLabel(tester, 'Projects · 1');
    expect(header.flagsCollection.isHeader, isTrue);

    // Adopt-existing-folder FAB reaches a 48dp target.
    final adopt = tester.getSemantics(
      find.byKey(const Key('adopt-existing-folder')),
    );
    expect(adopt.rect.width, greaterThanOrEqualTo(48));
    expect(adopt.rect.height, greaterThanOrEqualTo(48));

    handle.dispose();
  });
}
