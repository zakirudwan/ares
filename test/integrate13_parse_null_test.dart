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
    ('vault.code', {}, true),
    ('vault.unlock_prompt', {}, true),
    // Pre-existing tier: clarify/setup_beat/client.tool.
    ('clarify', {'question': 'Which?'}, true),
    ('clarify', {}, false),
    ('clarify', {'question': 'x' * (ngPromptFieldCapRunes + 1)}, false),
    ('setup_beat', {'beat': 'name'}, true),
    ('setup_beat', {'beat': 'nope'}, false),
    ('client.tool', {'toolset': 'phone'}, true),
    ('client.tool', {'toolset': 'other'}, false),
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
