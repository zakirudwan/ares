// Integrate12: parse-null decline, persistent_reasoning parser,
// agent_browser_engine dormant leaf, sidebar/markdown wiring gates.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_engine.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/nextgen/data/model_catalog.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedConnection _conn() => SavedConnection(
  id: 'c1',
  label: 'Home',
  host: '10.0.0.5',
  port: 9119,
  apiKey: 'test',
  desktopGatewayUrl: 'http://10.0.0.5:9119',
  singleLogin: true,
  signInMethod: 'none',
  dashboardProxied: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('meta sanitizer explicit null', () {
    test('clearing writes survive, invalid values still drop', () {
      final clean = BotRosterProfile.sanitizeLook({
        'sectionId': null,
        'sectionName': null,
        'title': 'x' * 501,
        'pinned': true,
      });
      expect(clean.containsKey('sectionId'), isTrue);
      expect(clean['sectionId'], isNull);
      expect(clean.containsKey('sectionName'), isTrue);
      expect(clean.containsKey('title'), isFalse);
      expect(clean['pinned'], isTrue);
      // The merged save shape: a null patch over a filed base must
      // keep the null, not resurrect the old section.
      final merged = BotRosterProfile.sanitizeLook({
        'sectionId': 'sec-a',
        ...{'sectionId': null, 'sectionName': null},
      });
      expect(merged, {'sectionId': null, 'sectionName': null});
    });
  });

  group('parse-null decline at the gateway', () {
    late NextGenGateway gateway;
    setUp(() => gateway = NextGenGateway(_conn()));
    tearDown(() => gateway.dispose());

    bool accept(String method, Map<String, dynamic> params) =>
        gateway.acceptServerRequest(
          GatewayServerRequest.forTesting(
            id: 'r-$method',
            method: method,
            params: params,
          ),
        );

    test('malformed clarify/setup_beat/client.tool are declined', () {
      expect(accept('clarify', {}), isFalse);
      expect(accept('clarify', {'questions': []}), isFalse);
      expect(
        accept('clarify', {
          'questions': [
            {'question': 'no qid'},
          ],
        }),
        isFalse,
      );
      expect(accept('setup_beat', {'beat': 'nope'}), isFalse);
      expect(accept('setup_beat', {}), isFalse);
      expect(accept('client.tool', {'toolset': 'other'}), isFalse);
      expect(gateway.openRequests, isEmpty);
    });

    test('parseable prompts are still accepted', () {
      expect(accept('clarify', {'question': 'Which?'}), isTrue);
      expect(
        accept('clarify', {
          'questions': [
            {'qid': 'q1', 'question': 'Which?'},
          ],
        }),
        isTrue,
      );
      for (final beat in [
        'name',
        'theme',
        'layout',
        'connectors',
        'plugins',
        'tour',
        'build',
      ]) {
        expect(accept('setup_beat', {'beat': beat}), isTrue, reason: beat);
      }
      // Integrate14: tool name required non-blank.
      expect(accept('client.tool', {'toolset': 'phone'}), isFalse);
      expect(
        accept('client.tool', {'toolset': 'phone', 'tool': 'tap'}),
        isTrue,
      );
      // Integrate13 tier-1: blind approval declines; sudo keeps
      // its generic-prompt behaviour (fallback body).
      expect(accept('approval', {}), isFalse);
      expect(accept('sudo', {}), isTrue);
    });

    test('canonical malformed clarify never enters openRequests', () {
      gateway.debugEmit(
        StreamEvent(
          type: 'clarify.request',
          data: {'prompt_id': 'p1'},
          sessionId: 's1',
        ),
      );
      expect(gateway.openRequests, isEmpty);
      gateway.debugEmit(
        StreamEvent(
          type: 'clarify.request',
          data: {'prompt_id': 'p2', 'question': 'Which?'},
          sessionId: 's1',
        ),
      );
      expect(gateway.openRequests.keys, contains('p2'));
    });
  });

  group('persistent_reasoning parser', () {
    NgCatalogModel model(Object? cap) => NgModelCatalog.fromOptions({
      'providers': [
        {
          'slug': 'p',
          'models': ['m'],
          'capabilities': {'m': cap},
        },
      ],
    }).model('p', 'm')!;

    test('true/false/absent/malformed are three distinct states', () {
      expect(
        model({
          'reasoning': true,
          'persistent_reasoning': true,
        }).persistentReasoning,
        isTrue,
      );
      expect(
        model({'persistent_reasoning': false}).persistentReasoning,
        isFalse,
      );
      expect(model({'reasoning': true}).persistentReasoning, isNull);
      for (final bad in ['true', 1, null]) {
        final m = model({'reasoning': true, 'persistent_reasoning': bad});
        expect(m.persistentReasoning, isNull);
        expect(m.reasoning, isTrue, reason: 'sibling field intact');
      }
      expect(model('not-a-map').persistentReasoning, isNull);
    });
  });

  test('agent_browser_engine leaf: nav event kinds', () {
    expect(AgentBrowserNavEventKind.values, hasLength(6));
    const event = AgentBrowserNavEvent(
      kind: AgentBrowserNavEventKind.urlChanged,
      url: 'https://example.com',
    );
    expect(event.url, 'https://example.com');
  });

  test('sidebar/markdown wiring gates are pinned in headers', () {
    final sidebar = File(
      'lib/nextgen/ui/sidebar_shortcuts_ui.dart',
    ).readAsStringSync();
    expect(sidebar, contains('WIRING GATE (a11y, pre-wiring)'));
    for (final dead in ['kanban', 'projects', 'memory', 'skills', 'models']) {
      expect(sidebar, contains(dead), reason: dead);
    }
    final markdown = File(
      'lib/nextgen/ui/markdown_prose.dart',
    ).readAsStringSync();
    expect(markdown, contains('WIRING GATE (a11y, pre-wiring)'));
    expect(markdown, contains('isAgentMention'));
    expect(markdown, contains('header semantics'));
    expect(
      markdown,
      isNot(contains('Dormant semantics tests pin the current state')),
      reason: 'the inaccurate pin claim is gone',
    );
  });
}
