import 'package:hermes_android/l10n/app_localizations.dart';
import '../../src/rust/api/sensitive_preview.dart' as rust_sensitive;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class SensitivePromptPlanError extends StateError {
  SensitivePromptPlanError(super.message);
}

T _sensitivePlan<T>(T Function() call) {
  try {
    return call();
  } on SensitivePromptPlanError {
    rethrow;
  } catch (err) {
    throw SensitivePromptPlanError('plan failed: $err');
  }
}

enum GatewaySensitivePromptKind { sudo, secret }

/// A request-ID keyed password or secret prompt emitted by Hermes.
///
/// Values entered by the user are intentionally not part of this model so they
/// cannot be retained alongside chat or connection state.
class GatewaySensitivePromptRequest {
  final GatewaySensitivePromptKind kind;
  final String requestId;
  final String title;
  final String description;
  final String fieldLabel;

  const GatewaySensitivePromptRequest({
    required this.kind,
    required this.requestId,
    required this.title,
    required this.description,
    required this.fieldLabel,
  });

  static GatewaySensitivePromptRequest? fromEventData({
    required GatewaySensitivePromptKind kind,
    required Map<String, dynamic> data,
    AppLocalizations? l10n,
  }) {
    // Tier 10 (integrate24) F1: a present non-string identity/
    // env var/prompt only stringifies into a secret prompt
    // nobody sent; decline instead of asking under a spoof.
    for (final field in const ['request_id', 'env_var', 'prompt']) {
      if (data[field] != null && data[field] is! String) {
        throw SensitivePromptPlanError('sensitive field not string: $field');
      }
    }
    final requestIdRaw = data['request_id']?.toString() ?? '';
    final envVarRaw = data['env_var']?.toString() ?? '';
    final promptRaw = data['prompt']?.toString() ?? '';
    final requestId = requestIdRaw.trim();
    final envVar = envVarRaw.trim();
    final prompt = promptRaw.trim();
    final plan = _sensitivePlan(
      () => rust_sensitive.sensitivePromptPlan(
        requestId: requestIdRaw,
        envVar: envVarRaw,
        prompt: promptRaw,
      ),
    );
    // Decline sah: non-ASCII fields keep Dart trim. Never log plan values.
    if (plan == null) {
      if ('$requestIdRaw$envVarRaw$promptRaw'.codeUnits.every(
        (unit) => unit <= 127,
      )) {
        throw SensitivePromptPlanError('sensitive declined plain input');
      }
    } else {
      final want = requestId.isEmpty
          ? const <String>[]
          : [requestId, envVar, prompt];
      if (plan.length != want.length ||
          plan.asMap().entries.any((e) => e.value != want[e.key])) {
        throw SensitivePromptPlanError('sensitive plan mismatch');
      }
    }
    if (requestId.isEmpty) return null;

    if (kind == GatewaySensitivePromptKind.sudo) {
      return GatewaySensitivePromptRequest(
        kind: kind,
        requestId: requestId,
        title: l10n?.admin_password_needed ?? 'Administrator password needed',
        description:
            l10n?.hermes_needs_a_sudo_password_for_the_pending_terminal_command ??
            'Hermes needs a sudo password for the pending terminal command.',
        fieldLabel: l10n?.sudo_password ?? 'Sudo password',
      );
    }

    return GatewaySensitivePromptRequest(
      kind: kind,
      requestId: requestId,
      title: envVar.isEmpty ? (l10n?.secret_needed ?? 'Secret needed') : envVar,
      description: prompt.isEmpty
          ? (l10n?.hermes_needs_a_secret_for_the_pending_skill ??
                'Hermes needs a secret for the pending skill.')
          : prompt,
      fieldLabel: envVar.isEmpty
          ? (l10n?.secret_value ?? 'Secret value')
          : envVar,
    );
  }
}
