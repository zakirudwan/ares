// Integrate14 parse-null tier 2: malformed session_id, approval
// choices/flags/access, reason fallback, client.tool tool name,
// setup_beat scan/question caps, clarify duplicate qids. Parity:
// gateway accept == NgInputRequest.parse != null == predicate.
// Bare sudo/vault/secret/save_login behaviour is untouched.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedConnection _conn() => SavedConnection(
  id: 'c1',
  label: 'Home',
  host: '10.0.0.5',
  port: 9119,
  apiKey: 'test-key',
  desktopGatewayUrl: 'http://10.0.0.5:9119',
  singleLogin: true,
  signInMethod: 'none',
  dashboardProxied: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  final cases = <(String, Map<String, dynamic>, bool)>[
    // session_id: absent/null/num/normal string accept.
    ('approval', {'command': 'ls'}, true),
    ('approval', {'command': 'ls', 'session_id': null}, true),
    ('approval', {'command': 'ls', 'session_id': 42}, true),
    ('approval', {'command': 'ls', 'session_id': 4.5}, true),
    ('approval', {'command': 'ls', 'session_id': 's1'}, true),
    ('approval', {'command': 'ls', 'session_id': 'x' * 1024}, true),
    // Map/List/blank/overlong/bool decline, any method.
    (
      'approval',
      {
        'command': 'ls',
        'session_id': {'id': 's1'},
      },
      false,
    ),
    (
      'approval',
      {
        'command': 'ls',
        'session_id': ['s1'],
      },
      false,
    ),
    ('approval', {'command': 'ls', 'session_id': '  '}, false),
    ('approval', {'command': 'ls', 'session_id': ''}, false),
    ('approval', {'command': 'ls', 'session_id': 'x' * 1025}, false),
    ('approval', {'command': 'ls', 'session_id': true}, false),
    (
      'sudo',
      {
        'session_id': {'id': 's1'},
      },
      false,
    ),
    ('clarify', {'question': 'Which?', 'session_id': 7}, true),
    // Approval choices present non-List declines; null/List accept.
    ('approval', {'command': 'ls', 'choices': 'once'}, false),
    ('approval', {'command': 'ls', 'choices': 42}, false),
    (
      'approval',
      {
        'command': 'ls',
        'choices': {'once': true},
      },
      false,
    ),
    ('approval', {'command': 'ls', 'choices': null}, true),
    (
      'approval',
      {
        'command': 'ls',
        'choices': ['once', 'deny'],
      },
      true,
    ),
    // Flags present non-bool decline; bool/null accept.
    ('approval', {'command': 'ls', 'smart_denied': 'yes'}, false),
    ('approval', {'command': 'ls', 'smart_denied': 1}, false),
    ('approval', {'command': 'ls', 'allow_permanent': 'no'}, false),
    ('approval', {'command': 'ls', 'allow_session': 0}, false),
    ('approval', {'command': 'ls', 'smart_denied': true}, true),
    ('approval', {'command': 'ls', 'allow_permanent': false}, true),
    ('approval', {'command': 'ls', 'allow_session': null}, true),
    // access present outside {read, read_write} declines.
    ('approval', {'kind': 'access', 'path': '/tmp/x', 'access': 'read'}, true),
    (
      'approval',
      {'kind': 'access', 'path': '/tmp/x', 'access': 'read_write'},
      true,
    ),
    ('approval', {'kind': 'access', 'path': '/tmp/x'}, true),
    ('approval', {'kind': 'access', 'path': '/tmp/x', 'access': null}, true),
    (
      'approval',
      {'kind': 'access', 'path': '/tmp/x', 'access': 'write'},
      false,
    ),
    ('approval', {'kind': 'access', 'path': '/tmp/x', 'access': ''}, false),
    ('approval', {'kind': 'access', 'path': '/tmp/x', 'access': 42}, false),
    (
      'approval',
      {'kind': 'network', 'host': 'h.dev', 'access': 'admin'},
      false,
    ),
    // reason: valid sibling / alone accepts, malformed declines.
    ('approval', {'reason': 'Needs the folder'}, true),
    ('approval', {'command': 'ls', 'reason': 'List files'}, true),
    ('approval', {'command': 'ls', 'reason': 42}, false),
    (
      'approval',
      {'command': 'ls', 'reason': 'x' * (ngPromptFieldCapRunes + 1)},
      false,
    ),
    ('approval', {'kind': 'access', 'path': '/tmp/x', 'reason': 42}, false),
    (
      'approval',
      {'kind': 'network', 'host': 'h.dev', 'reason': 'Fetch it'},
      true,
    ),
    // client.tool tool required non-blank.
    ('client.tool', {'toolset': 'phone', 'tool': 'tap'}, true),
    ('client.tool', {'toolset': 'phone'}, false),
    ('client.tool', {'toolset': 'phone', 'tool': '  '}, false),
    ('client.tool', {'toolset': 'phone', 'tool': null}, false),
    // client.tool args present-but-malformed declines; absent/
    // null/Map with numeric or absent _timeout_ms accepts.
    ('client.tool', {'toolset': 'phone', 'tool': 'tap', 'args': 'x'}, false),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': ['x'],
      },
      false,
    ),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {'_timeout_ms': 'x'},
      },
      false,
    ),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {'_timeout_ms': 5000},
      },
      true,
    ),
    ('client.tool', {'toolset': 'phone', 'tool': 'tap', 'args': null}, true),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {'_timeout_ms': null},
      },
      true,
    ),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {for (var i = 0; i < 65; i++) 'k$i': i},
      },
      false,
    ),
    (
      'client.tool',
      {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {'x': 1},
      },
      true,
    ),
    // setup_beat scan cap 64 + question cap.
    ('setup_beat', {'beat': 'name'}, true),
    ('setup_beat', {'beat': 'name', 'question': 'Your name?'}, true),
    ('setup_beat', {'beat': 'name', 'question': 42}, false),
    (
      'setup_beat',
      {'beat': 'name', 'question': 'x' * (ngPromptFieldCapRunes + 1)},
      false,
    ),
    (
      'setup_beat',
      {
        'beat': 'layout',
        'card': {
          'options': [
            for (var i = 0; i < 64; i++) {'id': 'o$i', 'label': 'O$i'},
          ],
        },
      },
      true,
    ),
    (
      'setup_beat',
      {
        'beat': 'layout',
        'card': {
          'options': [
            for (var i = 0; i < 65; i++) {'id': 'o$i', 'label': 'O$i'},
          ],
        },
      },
      false,
    ),
    (
      'setup_beat',
      {
        'beat': 'plugins',
        'card': {
          'plugins': [for (var i = 0; i < 65; i++) 'p$i'],
        },
      },
      false,
    ),
    (
      'setup_beat',
      {
        'beat': 'connectors',
        'card': {
          'suggested': [for (var i = 0; i < 65; i++) 'c$i'],
        },
      },
      false,
    ),
    // clarify duplicate qid declines; distinct accept.
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': 'One?'},
          {'qid': 'q1', 'question': 'Two?'},
        ],
      },
      false,
    ),
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': 'One?'},
          {'qid': 'q2', 'question': 'Two?'},
        ],
      },
      true,
    ),
    // Bare tier-2 untouched.
    ('sudo', {}, true),
    ('vault.code', {}, true),
    ('vault.unlock_prompt', {}, true),
    ('secret', {'env_var': 'API_KEY'}, true),
    ('vault.save_login', {'site': 'github.com'}, true),
  ];

  test('gateway accept == parse != null == expected (parity)', () {
    for (final (index, (method, params, expected)) in cases.indexed) {
      final gateway = NextGenGateway(_conn());
      addTearDown(gateway.dispose);
      final accepted = gateway.acceptServerRequest(
        GatewayServerRequest.forTesting(
          id: 'r$index',
          method: method,
          params: params,
        ),
      );
      final parsed = NgInputRequest.parse(
        NgServerRequest(
          GatewayServerRequest.forTesting(
            id: 'r$index',
            method: method,
            params: params,
          ),
        ),
      );
      expect(accepted, expected, reason: '$method $params');
      expect(parsed != null, expected, reason: 'parse parity $method');
      expect(
        ngServerRequestParseable(method: method, id: 'r$index', params: params),
        expected,
        reason: 'predicate $method',
      );
    }
  });

  test('reason is the body fallback when description is absent', () {
    final parsed = NgInputRequest.parse(
      NgServerRequest(
        GatewayServerRequest.forTesting(
          id: 'a',
          method: 'approval',
          params: {'command': 'ls', 'reason': 'List the folder'},
        ),
      ),
    )!;
    expect(parsed.body, 'List the folder');
    final access = NgInputRequest.parse(
      NgServerRequest(
        GatewayServerRequest.forTesting(
          id: 'b',
          method: 'approval',
          params: {
            'kind': 'access',
            'path': '/tmp/x',
            'access': 'read',
            'reason': 'Read the export',
          },
        ),
      ),
    )!;
    expect(access.body, contains('Read the export'));
  });
}
