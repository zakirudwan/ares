// Integrate13 parse-null tier 1: blind approval/secret/save_login
// decline at the gateway AND parse to null (single source of truth
// ngServerRequestParseable, parity asserted per case); wrong-type
// and oversize prompt fields decline, explicit-null beside a valid
// sibling accepts; choices clamp mirrors classic; sudo/vault tier 2
// never decline bare.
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
  apiKey: 'test',
  desktopGatewayUrl: 'http://10.0.0.5:9119',
  singleLogin: true,
  signInMethod: 'none',
  dashboardProxied: true,
);

/// Gateway whose transport flips ownership mid-call, to prove
/// callGuarded re-checks maySend AFTER the call returns.
class _FlipGateway extends NextGenGateway {
  _FlipGateway(super.connection, {required this.onCall});
  final void Function() onCall;
  int callCount = 0;

  @override
  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    callCount++;
    onCall();
    return {'ok': true};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  // (method, params, parseable)
  final cases = <(String, Map<String, dynamic>, bool)>[
    // Approval blind / targets.
    ('approval', {}, false),
    ('approval', {'kind': 'access'}, false),
    ('approval', {'kind': 'access', 'path': '  '}, false),
    ('approval', {'kind': 'access', 'path': '/tmp/x'}, true),
    ('approval', {'kind': 'access', 'path': null, 'host': 'h'}, false),
    ('approval', {'kind': 'network'}, false),
    ('approval', {'kind': 'network', 'host': 'example.com'}, true),
    ('approval', {'command': 'ls'}, true),
    ('approval', {'description': 'List files'}, true),
    ('approval', {'tool_name': 'shell'}, true),
    ('approval', {'command': ' ', 'description': '', 'tool_name': null}, false),
    // Explicit null beside a valid sibling accepts.
    ('approval', {'command': null, 'description': 'Do it'}, true),
    ('approval', {'command': 'ls', 'description': null}, true),
    // Wrong type declines even beside a valid sibling.
    ('approval', {'command': 42, 'description': 'Do it'}, false),
    ('approval', {'kind': 'access', 'path': 42}, false),
    ('approval', {'kind': 42, 'command': 'ls'}, false),
    // Wrong-type/oversize description declines even beside a
    // valid access path / network host target.
    (
      'approval',
      {'kind': 'access', 'path': '/tmp/x', 'description': 42},
      false,
    ),
    (
      'approval',
      {
        'kind': 'network',
        'host': 'example.com',
        'description': 'x' * (ngPromptFieldCapRunes + 1),
      },
      false,
    ),
    (
      'approval',
      {'kind': 'access', 'path': '/tmp/x', 'description': 'Read it'},
      true,
    ),
    // Oversize declines, never truncates; at cap accepts.
    ('approval', {'command': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('approval', {'command': 'x' * ngPromptFieldCapRunes}, true),
    // Secret blind.
    ('secret', {}, false),
    ('secret', {'env_var': '', 'prompt': '  '}, false),
    ('secret', {'env_var': 'API_KEY'}, true),
    ('secret', {'prompt': 'Enter the key'}, true),
    ('secret', {'env_var': null, 'prompt': 'Enter the key'}, true),
    ('secret', {'env_var': 42, 'prompt': 'Enter the key'}, false),
    ('secret', {'prompt': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    // Save login blind.
    ('vault.save_login', {}, false),
    ('vault.save_login', {'site': '', 'origin': null}, false),
    ('vault.save_login', {'site': 'github.com'}, true),
    ('vault.save_login', {'origin': 'https://github.com'}, true),
    ('vault.save_login', {'site': null, 'origin': 'https://x.dev'}, true),
    ('vault.save_login', {'site': 42, 'origin': 'https://x.dev'}, false),
    // Tier 2 never declines bare.
    ('sudo', {}, true),
    ('sudo', {'prompt': 'Password for apt'}, true),
    ('sudo', {'command': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('sudo', {'command': 42}, false),
    ('sudo', {'prompt': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('sudo', {'prompt': 42, 'command': 'apt update'}, false),
    ('vault.code', {}, true),
    ('vault.unlock_prompt', {}, true),
    ('vault.code', {'site': 42}, false),
    ('vault.code', {'site': 'github.com', 'hint': 42}, false),
    ('vault.code', {'hint': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('vault.unlock_prompt', {'display_name': 42}, false),
    ('vault.unlock_prompt', {'backend': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('approval', {'command': 'ls', 'description': 42}, false),
    ('secret', {'env_var': 'API_KEY', 'prompt': 42}, false),
    ('vault.save_login', {'site': 'github.com', 'origin': 42}, false),
    // Pre-existing tier: clarify/setup_beat/client.tool.
    ('clarify', {'question': 'Which?'}, true),
    ('clarify', {}, false),
    ('clarify', {'question': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': 42},
        ],
      },
      false,
    ),
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': 'Which one?'},
        ],
      },
      true,
    ),
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': 'x' * (ngPromptFieldCapRunes + 1)},
        ],
      },
      false,
    ),
    // Cap counts runes, not UTF-16 code units: 8192 astral emoji
    // (16384 code units) accept, 8193 decline.
    ('approval', {'command': '😀' * ngPromptFieldCapRunes}, true),
    ('approval', {'command': '😀' * (ngPromptFieldCapRunes + 1)}, false),
    // NBSP + ideographic space only is blank, not a prompt.
    ('approval', {'command': '\u00a0\u3000'}, false),
    ('secret', {'prompt': '\u00a0\u3000'}, false),
    ('approval', {'command': '\u00a0ls\u3000'}, true),
    ('setup_beat', {'beat': 'name'}, true),
    ('setup_beat', {'beat': 'nope'}, false),
    // Integrate14: tool name required non-blank (was accept).
    ('client.tool', {'toolset': 'phone'}, false),
    ('client.tool', {'toolset': 'phone', 'tool': 'tap'}, true),
    ('client.tool', {'toolset': 'other'}, false),
    ('client.tool', {'toolset': 'phone', 'tool': 42}, false),
    ('clarify', {'question': '   '}, false),
    (
      'clarify',
      {
        'questions': [
          {'qid': 42, 'question': 'Which?'},
        ],
      },
      false,
    ),
    (
      'clarify',
      {
        'questions': [
          {'qid': 'q1', 'question': null},
        ],
      },
      false,
    ),
    (
      'clarify',
      {
        'questions': [
          for (var i = 0; i < 65; i++) {'qid': 'q$i', 'question': 'Which?'},
        ],
      },
      false,
    ),
    ('unknown.method', {}, false),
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
      expect(parsed != null, expected, reason: 'parse parity $method $params');
      expect(
        ngServerRequestParseable(method: method, id: 'r$index', params: params),
        expected,
        reason: 'predicate $method',
      );
    }
  });

  NgInputRequest approval(Map<String, dynamic> params) => NgInputRequest.parse(
    NgServerRequest(
      GatewayServerRequest.forTesting(
        id: 'a',
        method: 'approval',
        params: {'command': 'ls', ...params},
      ),
    ),
  )!;

  group('choices clamp mirrors classic', () {
    test('smart_denied strips session/always from offered', () {
      expect(
        approval({
          'choices': ['once', 'session', 'always', 'deny'],
          'smart_denied': true,
        }).choices,
        ['once', 'deny'],
      );
    });
    test('allow_permanent false strips always', () {
      expect(
        approval({
          'choices': ['once', 'session', 'always'],
          'allow_permanent': false,
        }).choices,
        ['once', 'session', 'deny'],
      );
    });
    test('allow_session false strips session', () {
      expect(
        approval({
          'choices': ['once', 'session', 'always'],
          'allow_session': false,
        }).choices,
        ['once', 'always', 'deny'],
      );
    });
    test('once is not forced when offered without it', () {
      expect(
        approval({
          'choices': ['session', 'deny'],
        }).choices,
        ['session', 'deny'],
      );
      expect(
        approval({
          'choices': ['always'],
        }).choices,
        ['always', 'deny'],
      );
    });
    test('unknown-only offered falls back to default set', () {
      expect(
        approval({
          'choices': ['unknown'],
        }).choices,
        ['once', 'session', 'always', 'deny'],
      );
      expect(
        approval({
          'choices': ['unknown'],
          'allow_permanent': false,
        }).choices,
        ['once', 'session', 'deny'],
      );
    });
    test('clamp can leave deny only, honestly', () {
      expect(
        approval({
          'choices': ['session'],
          'allow_session': false,
        }).choices,
        ['deny'],
      );
    });
  });

  group('callGuarded maySend before/after', () {
    test('flip during the call throws stale, result discarded', () async {
      var owned = true;
      final gateway = _FlipGateway(_conn(), onCall: () => owned = false);
      addTearDown(gateway.dispose);
      await expectLater(
        gateway.callGuarded('server.plugins.list', {}, maySend: () => owned),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'stale_server_plugin_owner',
          ),
        ),
      );
      expect(gateway.callCount, 1, reason: 'call ran, reply discarded');
    });

    test('already stale refuses before any call', () async {
      final gateway = _FlipGateway(_conn(), onCall: () {});
      addTearDown(gateway.dispose);
      await expectLater(
        gateway.callGuarded('server.plugins.list', {}, maySend: () => false),
        throwsA(isA<StateError>()),
      );
      expect(gateway.callCount, 0, reason: 'zero network when stale');
    });

    test('owner stable through the call returns the result', () async {
      final gateway = _FlipGateway(_conn(), onCall: () {});
      addTearDown(gateway.dispose);
      expect(
        await gateway.callGuarded(
          'server.plugins.list',
          {},
          maySend: () => true,
        ),
        {'ok': true},
      );
      expect(
        await gateway.callGuarded('server.plugins.list', {}),
        {'ok': true},
        reason: 'no guard supplied, plain call',
      );
    });
  });

  test('sudo prompt becomes body, bare sudo keeps fallback body', () {
    final withPrompt = NgInputRequest.parse(
      NgServerRequest(
        GatewayServerRequest.forTesting(
          id: 's1',
          method: 'sudo',
          params: {'prompt': 'Password to install updates'},
        ),
      ),
    )!;
    expect(withPrompt.body, 'Password to install updates');
    final bare = NgInputRequest.parse(
      NgServerRequest(
        GatewayServerRequest.forTesting(id: 's2', method: 'sudo', params: {}),
      ),
    )!;
    expect(bare.body, isNotEmpty);
    expect(bare.body, isNot('Password to install updates'));
  });
}
