// Where Switch to cannot re-run the failed turn (a REST connection has no
// regenerate), the failure card says so before the switch, on the card and
// in its confirm, and confirming only switches.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/failure_recovery.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/failure_recovery_card.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

const _surface = {
  'layer': 'provider',
  'code': 'usage_window',
  'message': 'Usage limit reached',
  'usage_limit': {
    'suggestions': [
      {'model': 'gpt-5-mini', 'label': 'GPT-5 mini', 'provider': 'openai'},
    ],
  },
};

Widget _card({required bool switchRetries, required List<String> log}) =>
    MaterialApp(
      theme: hermesTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: FailureRecoveryCard(
          message: 'Usage limit reached',
          recovery: presentRecovery(FailureSurface.parse(_surface), nowMs: 0),
          diagnosticsText: '',
          onRetry: () => log.add('retry'),
          onChooseModel: () => log.add('picker'),
          onSwitchTo: (s) async => log.add('switch ${s.model}'),
          switchRetries: switchRetries,
        ),
      ),
    );

void main() {
  test('failure layer/code index order matches the Rust index contract', () {
    // failure_actions_plan in rust/src/api/failure_rewind.rs branches
    // on these indices; reordering either Dart set breaks the plan.
    expect(kFailureLayers.toList(), [
      'provider',
      'endpoint',
      'streaming',
      'auth',
      'billing',
      'gateway',
      'runtime',
      'disk',
    ]);
    final codes = kKnownFailureCodes.toList();
    expect(codes, hasLength(40));
    expect(codes[2], 'billing');
    expect(codes[3], 'rate_limit');
    expect(codes[4], 'upstream_rate_limit');
    expect(codes[7], 'timeout');
    expect(codes[9], 'ssl_cert_verification');
    expect(codes[10], 'upstream_blocked');
    expect(codes[11], 'context_overflow');
    expect(codes[12], 'payload_too_large');
    expect(codes[13], 'model_not_found');
    expect(codes[14], 'provider_policy_blocked');
    expect(codes[15], 'content_policy_blocked');
    expect(codes[16], 'format_error');
    expect(codes[17], 'truncated');
    expect(codes[20], 'loop_error');
    expect(codes[21], 'SESSION_NOT_OWNED');
    expect(codes[22], 'SESSION_OWNER_BUSY');
    expect(codes[23], 'cron_session_read_only');
    expect(codes[24], 'session_read_only');
    expect(codes[25], 'workspace_unavailable');
    expect(codes[26], 'launch_credentials_unavailable');
    expect(codes[27], 'local_runtime_unavailable');
    expect(codes[28], 'SESSION_OWNER_UNCONFIRMED');
    expect(codes[29], 'agent_init_failed');
    expect(codes[30], 'disk_full');
    expect(codes[32], 'free_tier_disabled');
    expect(codes[34], 'free_tier_at_capacity');
    expect(codes[37], 'free_tier_outage');
    expect(codes[38], 'free_tier_refused');
    expect(codes[39], 'usage_window');
  });

  testWidgets('REST: the card and its confirm say the turn will not run '
      'again; confirming only switches', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_card(switchRetries: false, log: log));
    const note =
        "Switching changes the model only: this connection can't run the "
        'failed turn again. Send it again after switching.';
    expect(find.text(note), findsOneWidget, reason: 'said before the switch');
    await tester.tap(find.text('Switch to GPT-5 mini'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('this connection can'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Switch model'));
    await tester.pumpAndSettle();
    expect(log, ['switch gpt-5-mini']);
  });

  testWidgets('a connection that regenerates shows no such note', (
    tester,
  ) async {
    await tester.pumpWidget(_card(switchRetries: true, log: []));
    expect(find.text('Switch to GPT-5 mini'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('failure-card-switch-no-retry')),
      findsNothing,
    );
  });
}
