// Agents/Fleet/Discover/Local routing from the command palette and
// hermes://open deep links: navigation-only, same screen construction
// as More (BotsScreen/FleetScreen) and Settings (NgLocalRuntimeScreen),
// local gated on isSupported, existing l10n labels only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final mainPage = File('lib/nextgen/ui/main_page.dart').readAsStringSync();
  final sidebar = File(
    'lib/nextgen/ui/sessions_sidebar.dart',
  ).readAsStringSync();

  test('helpers construct the same screens as More/Settings', () {
    expect(mainPage, contains('void _openAgents()'));
    expect(mainPage, contains('BotsScreen('));
    expect(mainPage, contains('owner: scope.gateway.workspace'));
    expect(mainPage, contains('route: scope.gateway.workspace.route()'));
    expect(mainPage, contains('connection: scope.connection'));
    expect(mainPage, contains('void _openFleet()'));
    expect(mainPage, contains('FleetScreen('));
    expect(mainPage, contains('serving: scope.gateway.workspace'));
    expect(mainPage, contains('label: scope.connection.label'));
    expect(mainPage, contains('void _openLocal()'));
    expect(mainPage, contains('NgLocalRuntimeScreen('));
    expect(mainPage, contains('connManager: scope.connManager'));
    expect(mainPage, contains('controller: localCtrl'));
    expect(mainPage, contains('scope.useLocalConnection?.call(saved)'));
    // Unsupported on-device runtime: helper is a no-op.
    expect(mainPage, contains('if (!localCtrl.isSupported) return;'));
  });

  test('palette entries nav-agents/nav-fleet/nav-local, local conditional', () {
    expect(mainPage, contains("id: 'nav-agents'"));
    expect(mainPage, contains('label: ngL.ng_more_bots'));
    expect(mainPage, contains("id: 'nav-fleet'"));
    expect(mainPage, contains('label: ngL.ng_release_more_gateway_fleet'));
    expect(mainPage, contains("id: 'nav-discover'"));
    expect(mainPage, contains('label: ngL.ng_discover_title'));
    // Fleet must not claim Discover any more.
    expect(mainPage, isNot(contains("keywords: const ['fleet', 'discover'")));
    expect(mainPage, contains("id: 'nav-local'"));
    expect(mainPage, contains('label: ngL.ng_local_title'));
    // nav-local only offered where the local runtime is supported.
    final localEntry = mainPage.indexOf("id: 'nav-local'");
    final gate = mainPage.lastIndexOf('.isSupported', localEntry);
    expect(gate, greaterThan(mainPage.indexOf("id: 'nav-fleet'")));
    expect(mainPage, contains("case 'nav-agents':"));
    expect(mainPage, contains("case 'nav-fleet':"));
    expect(mainPage, contains("case 'nav-local':"));
  });

  test('deep links /agents|/bots /fleet /discover /local route only', () {
    expect(mainPage, contains("path == '/agents' || path == '/bots'"));
    expect(mainPage, contains("path == '/fleet'"));
    expect(mainPage, contains("path == '/discover'"));
    expect(
      mainPage,
      isNot(contains("path == '/fleet' || path == '/discover'")),
    );
    expect(mainPage, contains('void _openDiscover()'));
    expect(mainPage, contains('NgDiscoverPage()'));
    // The /discover branch itself must open Discover, not Fleet:
    // a mutant swapping the call inside the branch must go red.
    final discoverBranch = mainPage.indexOf("path == '/discover'");
    final branchBody = mainPage.substring(
      discoverBranch,
      mainPage.indexOf('} else if', discoverBranch),
    );
    expect(branchBody, contains('_openDiscover()'));
    expect(branchBody, isNot(contains('_openFleet()')));
    final paletteCase = mainPage.indexOf("case 'nav-discover':");
    final paletteBody = mainPage.substring(
      paletteCase,
      mainPage.indexOf("case '", paletteCase + 10),
    );
    expect(paletteBody, contains('_openDiscover()'));
    expect(paletteBody, isNot(contains('_openFleet()')));
    expect(mainPage, contains("path == '/local'"));
    // Navigation-only: the three helpers push a route and nothing else.
    for (final helper in [
      '_openAgents',
      '_openFleet',
      '_openDiscover',
      '_openLocal',
    ]) {
      final start = mainPage.indexOf('void $helper()');
      final end = mainPage.indexOf('\n  }', start);
      final body = mainPage.substring(start, end);
      expect(body, contains('Navigator.of(context).push'), reason: helper);
      expect(body, isNot(contains('send')), reason: helper);
      expect(body, isNot(contains('execute')), reason: helper);
    }
  });

  test('sidebar tiles agents/fleet/local, local gated + listened', () {
    for (final d in ['agents', 'fleet', 'local']) {
      expect(sidebar, contains('  $d,'), reason: 'NgDestination.$d');
    }
    expect(sidebar, contains('NgDestination.agents'));
    expect(sidebar, contains('NgDestination.fleet'));
    expect(sidebar, contains('NgDestination.local'));
    expect(sidebar, contains('ngL.ng_more_bots'));
    expect(sidebar, contains('ngL.ng_release_more_gateway_fleet'));
    expect(sidebar, contains('ngL.ng_local_title'));
    // Local tile only where supported, appearing after controller init.
    expect(sidebar, contains('if (localCtrl.isSupported)'));
    expect(sidebar, contains('ListenableBuilder('));
    expect(sidebar, contains('listenable: localCtrl'));
    // _go delegates to the palette/deeplink helpers, nothing new sent.
    expect(mainPage, contains('case NgDestination.agents:'));
    expect(mainPage, contains('case NgDestination.fleet:'));
    expect(mainPage, contains('case NgDestination.local:'));
  });

  test('sidebar tiles are merged labelled buttons, >=48dp', () {
    expect(sidebar, contains("ValueKey('ng-sidebar-\${d.name}')"));
    expect(sidebar, contains('Semantics('));
    expect(sidebar, contains('button: true,'));
    expect(sidebar, contains('label: label,'));
    expect(sidebar, contains('ExcludeSemantics('));
    expect(sidebar, contains('BoxConstraints(minHeight: 48)'));
  });
}
