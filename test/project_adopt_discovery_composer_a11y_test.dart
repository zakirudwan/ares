// Accessibility coverage for project settings, the adopt
// sheet, workspace discovery and composer subcomponents
// (spec: docs/hermes-project-adopt-discovery-composer-a11y.md).
// WCAG: grouping and headers (1.3.1), colour not the only
// signal (1.4.1), touch targets >=48dp (2.5.5), name/role/
// value incl. checked/selected/expanded (4.1.2), status
// messages (4.1.3). Behaviour itself is covered by
// project_settings_view_test, adopt_project_folder_sheet_test,
// workspace_discovery_test and the composer suites; this file
// only proves how the surfaces are read with assistive tech.
// Slash suggestions need a gateway scope, so those follow the
// same Semantics(container, button, selected, label) pattern
// proven here plus the slash regression suites.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/context_status.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/project_folder_discovery.dart';
import 'package:hermes_android/core/services/projects_root_resolver.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/adopt_project_folder_sheet.dart';
import 'package:hermes_android/core/widgets/composer_context_status.dart';
import 'package:hermes_android/core/widgets/project_settings_view.dart';
import 'package:hermes_android/core/widgets/voice_composer_controls.dart';
import 'package:hermes_android/core/widgets/workspace_discovery_view.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// The semantics node whose label contains [text], read from
/// the real semantics tree. Ancestor boundaries concatenate
/// child labels, so the most specific node has the shortest
/// label.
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
    if (node.label.contains(text) &&
        (found == null || node.label.length < found!.label.length)) {
      found = node;
    }
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  expect(found, isNotNull, reason: 'no semantics node labelled $text');
  return found!;
}

void _semanticsTap(WidgetTester tester, SemanticsNode node) {
  tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
    node.id,
    SemanticsAction.tap,
  );
}

typedef _Json = Map<String, dynamic>;

class _Dashboard extends Fake implements DashboardClient {
  _Dashboard(this.baseUrl, this.gatewayProfile);
  @override
  final String baseUrl;
  @override
  final String? gatewayProfile;
}

/// Project-settings socket: one project, Alpha, not active.
class _ProjectSocket extends Fake implements WsClient {
  @override
  String get baseUrl => 'https://example.invalid';
  @override
  int socketEpoch = 1;
  @override
  Future<_Json> waitForGatewayReady({Duration? timeout}) async => {};
  final calls = <String>[];

  @override
  Future<_Json> send(
    String method,
    _Json params, {
    Duration? timeout,
    void Function()? onSent,
    bool includeProfile = true,
  }) async {
    calls.add(method);
    final row = <String, dynamic>{
      'id': 'p_abcdef01',
      'slug': 'alpha',
      'name': 'Alpha',
      'icon': null,
      'color': null,
      'created_at': 123,
      'archived': false,
      'folders': [
        {'path': '/server/base', 'is_primary': true, 'label': 'Base'},
      ],
    };
    final reply = switch (method) {
      'projects.list' => {
        'projects': [row],
        'active_id': null,
      },
      'projects.get' => {'project': row},
      'projects.set_active' => {'active_id': params['id']},
      _ => throw StateError('Unexpected RPC $method'),
    };
    return {'result': reply};
  }
}

/// Discovery socket: two repos under an enabled policy.
class _DiscoverySocket extends Fake implements WsClient {
  @override
  String get baseUrl => 'https://gateway.invalid/work';
  @override
  int socketEpoch = 1;
  @override
  Future<_Json> waitForGatewayReady({Duration? timeout}) async => {};

  @override
  Future<_Json> send(
    String method,
    _Json params, {
    Duration? timeout,
    void Function()? onSent,
    bool includeProfile = true,
  }) async {
    expect(method, 'projects.discover_repos');
    return {
      'result': {
        'repos': [
          {'root': '/src/repo', 'label': 'Repo', 'sessions': 0},
          {'root': '/elsewhere/desk', 'label': 'Desk', 'sessions': 3},
        ],
        'discovery_policy': {
          'enabled': true,
          'roots': ['/src'],
          'exclude_paths': ['/src/skip'],
        },
      },
    };
  }
}

RemoteWorkspaceOwner _owner(WsClient socket, String id, String url) =>
    RemoteWorkspaceOwner(
      connectionId: id,
      expectedBaseUrl: url,
      profile: 'work',
      dashboard: _Dashboard(url, 'work'),
      connect: () async => socket,
      ownsSocket: (ws) => identical(ws, socket),
    );

class _StubDiscovery extends ProjectFolderDiscovery {
  _StubDiscovery(this.result);
  final ProjectFolderDiscoveryResult result;
  @override
  Future<ProjectFolderDiscoveryResult> scan({
    required Iterable registered,
  }) async => result;
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: hermesTheme(Brightness.dark),
  home: home,
);

void main() {
  testWidgets('adopt sheet: header, named tiles, disabled registered, '
      'live notice, 48dp submit', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? adopted;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: AdoptProjectFolderSheet(
            discovery: _StubDiscovery(
              const ProjectFolderDiscoveryResult(
                status: ProjectFolderDiscoveryStatus.ready,
                root: '/root/projects',
                rootSource: ProjectsRootSource.configured,
                folders: [
                  DiscoveredProjectFolder(
                    name: 'known',
                    path: '/root/projects/known',
                    registered: true,
                    registeredProjectName: 'Known',
                  ),
                  DiscoveredProjectFolder(
                    name: 'ledger',
                    path: '/root/projects/ledger',
                  ),
                ],
              ),
            ),
            registered: const [],
            adopt: ({required String name, required String path}) async {
              adopted = '$name $path';
              throw StateError('stop here');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = _nodeWithLabel(tester, 'Add an existing folder');
    expect(title.flagsCollection.isHeader, isTrue);
    final close = _nodeWithLabel(tester, 'Close');
    expect(close.flagsCollection.isButton, isTrue);
    expect(close.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    final known = _nodeWithLabel(tester, 'known · Already a Project: Known');
    expect(known.flagsCollection.isButton, isFalse);
    expect(known.flagsCollection.isEnabled, Tristate.isFalse);

    final ledger = _nodeWithLabel(tester, 'ledger · /root/projects/ledger');
    expect(ledger.flagsCollection.isButton, isTrue);
    expect(ledger.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, ledger);
    await tester.pumpAndSettle();
    expect(adopted, 'ledger /root/projects/ledger');
    // The failure notice is announced as a live region.
    final notice = _nodeWithLabel(tester, 'stop here');
    expect(notice.flagsCollection.isLiveRegion, isTrue);

    expect(
      tester.getRect(find.byKey(const Key('adopt-folder-submit'))).height,
      greaterThanOrEqualTo(48),
    );
    handle.dispose();
  });

  testWidgets('voice composer: semantics tap activates paused/start, '
      'paused target is 48dp', (tester) async {
    final handle = tester.ensureSemantics();
    var continued = 0;
    var started = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Column(
            children: [
              VoiceComposerPausedIndicator(
                onContinue: () => continued++,
                onDismiss: () {},
              ),
              VoiceComposerStartButton(
                enabled: true,
                onPressed: () => started++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final paused = _nodeWithLabel(tester, 'Dictation paused');
    expect(paused.flagsCollection.isButton, isTrue);
    expect(paused.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(paused.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, paused);
    expect(continued, 1);

    final start = _nodeWithLabel(tester, 'Start voice input');
    expect(start.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    _semanticsTap(tester, start);
    expect(started, 1);
    handle.dispose();
  });

  testWidgets('composer status sheet: header, named checked rows toggle; '
      'breakdown loading is a live region', (tester) async {
    final handle = tester.ensureSemantics();
    var layout = StatusBarLayout.defaults();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Column(
            children: [
              ComposerContextStatus(
                layout: layout,
                usage: const UsageReading(
                  contextUsed: 65000,
                  contextMax: 100000,
                  contextPercent: 65,
                ),
                breakdownLoading: true,
                compact: false,
                showMenu: false,
                maxHeight: 400,
                onLayout: (next) => layout = next,
              ),
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showComposerStatusSheet(
                    context: context,
                    layout: layout,
                    usage: const UsageReading(),
                    breakdown: null,
                    runningSinceMs: null,
                    sessionSinceMs: null,
                    onLayout: (next) => layout = next,
                  ),
                  child: const Text('open sheet'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('composer-context-meter')));
    await tester.pumpAndSettle();
    final loading = _nodeWithLabel(tester, 'Loading context breakdown');
    expect(loading.flagsCollection.isLiveRegion, isTrue);

    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    final header = _nodeWithLabel(tester, 'Status');
    expect(header.flagsCollection.isHeader, isTrue);
    final contextRow = _nodeWithLabel(tester, 'Context');
    expect(contextRow.flagsCollection.isChecked, isNot(Tristate.none));
    final before = layout.visible('context-usage');
    _semanticsTap(tester, contextRow);
    await tester.pumpAndSettle();
    expect(layout.visible('context-usage'), isNot(before));
    handle.dispose();
  });

  testWidgets('project settings: headers, identity, named Set active and '
      'picker with selected menu item', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final socket = _ProjectSocket();
    final owner = _owner(socket, 'a11y-settings', 'https://example.invalid');
    addTearDown(owner.close);
    await tester.pumpWidget(
      _app(
        ProjectSettingsView(
          owner: owner,
          route: owner.route(),
          projectId: 'p_abcdef01',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      _nodeWithLabel(tester, 'Project settings').flagsCollection.isHeader,
      isTrue,
    );
    expect(
      _nodeWithLabel(tester, 'Appearance').flagsCollection.isHeader,
      isTrue,
    );
    expect(_nodeWithLabel(tester, 'Folders').flagsCollection.isHeader, isTrue);
    final identity = _nodeWithLabel(tester, 'Alpha · p_abcdef01');
    expect(identity.flagsCollection.isButton, isFalse);
    final setActive = _nodeWithLabel(tester, 'Set active · Alpha');
    expect(setActive.flagsCollection.isButton, isTrue);
    expect(setActive.rect.height, greaterThanOrEqualTo(48));

    final picker = _nodeWithLabel(tester, 'Choose Icon · Default');
    expect(picker.flagsCollection.isButton, isTrue);
    expect(picker.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    _semanticsTap(tester, picker);
    await tester.pumpAndSettle();
    final selected = _nodeWithLabel(tester, 'Default');
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    await tester.tap(find.text('Rocket'));
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('workspace discovery: header, grouped policy, filter '
      'button+expanded, named hide, 48dp scan', (tester) async {
    final handle = tester.ensureSemantics();
    final original = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = original);
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final owner = _owner(
      _DiscoverySocket(),
      'a11y-discovery',
      'https://gateway.invalid/work',
    );
    addTearDown(owner.close);
    await tester.pumpWidget(
      _app(WorkspaceDiscoveryView(owner: owner, route: owner.route())),
    );
    await tester.pumpAndSettle();

    expect(
      _nodeWithLabel(tester, 'Repository discovery').flagsCollection.isHeader,
      isTrue,
    );
    final policy = _nodeWithLabel(tester, 'Scanning: enabled');
    expect(policy.label, contains('Scan roots: /src'));
    expect(policy.label, contains('Excluded subtrees: /src/skip'));
    expect(
      _nodeWithLabel(tester, 'Gateway scan policy').flagsCollection.isHeader,
      isTrue,
    );
    final filter = _nodeWithLabel(tester, 'Filter results on this device');
    expect(filter.flagsCollection.isButton, isTrue);
    expect(filter.flagsCollection.isExpanded, Tristate.isFalse);
    final hide = _nodeWithLabel(tester, 'Hide /src/repo');
    expect(hide.flagsCollection.isButton, isTrue);
    expect(hide.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      tester
          .getRect(find.widgetWithText(OutlinedButton, 'Scan gateway roots'))
          .height,
      greaterThanOrEqualTo(48),
    );
    handle.dispose();
  });
}
