/// Failure-card actions, following Desktop's one-primary-plus-one-link table.
/// Actions this client cannot perform (billing, sign-in, local folders) are
/// named and then left off the card rather than shown as dead buttons.

library;

import '../../src/rust/api/failure_rewind.dart' as rust_failure;
import '../history/transcript_redaction.dart';

/// Rust failure plan failed or was malformed.
final class FailureRecoveryPlanError extends StateError {
  FailureRecoveryPlanError(super.message);
}

T _frPlan<T>(T Function() call) {
  try {
    return call();
  } on FailureRecoveryPlanError {
    rethrow;
  } catch (_) {
    throw FailureRecoveryPlanError('failure recovery plan failed');
  }
}

int? _frEpochPlan(List<double> plan, {required bool expectValue}) {
  if (plan.isEmpty) {
    if (expectValue) {
      throw FailureRecoveryPlanError('epoch plan missing value');
    }
    return null;
  }
  final v = plan.length == 1 ? plan.first : double.nan;
  if (!expectValue || !v.isFinite || v < 0 || v != v.roundToDouble()) {
    throw FailureRecoveryPlanError('epoch plan mismatch');
  }
  return v.toInt();
}

const kMaxTimerDelayMs = 2147483647;

/// Layer order is an index contract with Rust failure_actions_plan
/// (rust/src/api/failure_rewind.rs): provider 0, endpoint 1,
/// streaming 2, auth 3, billing 4, gateway 5, runtime 6, disk 7.
/// Do not reorder; pinned by test/failure_card_switch_note_test.dart.
const kFailureLayers = {
  'provider',
  'endpoint',
  'streaming',
  'auth',
  'billing',
  'gateway',
  'runtime',
  'disk',
};

/// Code order is an index contract with Rust failure_actions_plan
/// (rust/src/api/failure_rewind.rs by_code_index): the index of each
/// code in this set is what crosses to Rust. Do not reorder; pinned
/// by test/failure_card_switch_note_test.dart.
const kKnownFailureCodes = {
  'auth',
  'auth_permanent',
  'billing',
  'rate_limit',
  'upstream_rate_limit',
  'overloaded',
  'server_error',
  'timeout',
  'stream_drop',
  'ssl_cert_verification',
  'upstream_blocked',
  'context_overflow',
  'payload_too_large',
  'model_not_found',
  'provider_policy_blocked',
  'content_policy_blocked',
  'format_error',
  'truncated',
  'invalid_response',
  'empty_response',
  'loop_error',
  'SESSION_NOT_OWNED',
  'SESSION_OWNER_BUSY',
  'cron_session_read_only',
  'session_read_only',
  'workspace_unavailable',
  'launch_credentials_unavailable',
  'local_runtime_unavailable',
  'SESSION_OWNER_UNCONFIRMED',
  'agent_init_failed',
  'disk_full',
  'no_reply',
  'free_tier_disabled',
  'free_tier_rate_limited',
  'free_tier_at_capacity',
  'free_tier_model_not_free',
  'free_tier_route',
  'free_tier_outage',
  'free_tier_refused',
  'usage_window',
};

enum RecoveryAction {
  retry,
  retryAtReset,
  compress,
  chooseModel,
  switchToModel,
  switchProvider,
  startNewSession,
  editMessage,
  continueReply,
  updateApiKey,
  signInAgain,
  signInFreeTier,
  openBilling,
  useCredits,
  openProviderSettings,
  openSetupGuideTls,
  openSetupGuideLocal,
  openModelSettings,
  openHermesFolder,
}

class FailureActions {
  const FailureActions(this.primary, [this.secondary]);

  final RecoveryAction? primary;
  final RecoveryAction? secondary;
}

class ModelSuggestion {
  const ModelSuggestion({
    required this.model,
    required this.label,
    this.provider,
    this.note = '',
  });

  final String model;
  final String label;
  final String? provider;
  final String note;
}

class UsageLimitInfo {
  const UsageLimitInfo({this.suggestions = const [], this.credits});

  final List<ModelSuggestion> suggestions;

  /// `use_credits`, `add_credits` or `add_credits_and_keep_going` when sent.
  final String? credits;
}

class FailureSurface {
  const FailureSurface({
    required this.layer,
    required this.code,
    required this.retryable,
    this.provider,
    this.model,
    this.authKind,
    this.message,
    this.resetsAt,
    this.usageLimit,
    this.failedAt,
  });

  final String layer;
  final String code;
  final bool retryable;
  final String? provider;
  final String? model;
  final String? authKind;
  final String? message;
  final int? resetsAt;
  final UsageLimitInfo? usageLimit;
  final int? failedAt;

  /// Null when the payload has no recognised layer. Callers keep the plain
  /// error string and do not invent a code from its wording.
  static FailureSurface? parse(Object? raw) {
    if (raw is! Map) return null;
    // Tier 13: present non-bool retryable (null included)
    // declines; absent keeps the old retryable default.
    if (raw.containsKey('retryable') && raw['retryable'] is! bool) {
      return null;
    }
    final layer = raw['layer'];
    if (layer is! String || !_layerKnown(layer)) return null;
    final code = raw['code'];
    final provider = raw['provider'];
    final model = raw['model'];
    final auth = raw['auth_kind'];
    final message = raw['message'];
    final resets = raw['resets_at'];
    final failed = raw['failed_at'];
    return FailureSurface(
      layer: layer,
      code: code is String && kKnownFailureCodes.contains(code)
          ? code
          : 'unknown',
      retryable: raw['retryable'] != false,
      provider: provider is String && provider.isNotEmpty ? provider : null,
      model: model is String && model.isNotEmpty ? model : null,
      authKind: _authKind(auth),
      message: _message(message),
      resetsAt: _epoch(resets),
      usageLimit: _usageLimit(raw['usage_limit']),
      failedAt: _epoch(failed),
    );
  }
}

bool _layerKnown(String layer) => kFailureLayers.contains(layer);

String? _authKind(Object? auth) =>
    auth == 'oauth' || auth == 'api_key' ? auth as String : null;

String? _message(Object? message) =>
    message is String && message.trim().isNotEmpty ? message.trim() : null;

int? _epoch(Object? raw) {
  final expect = raw is num && raw.isFinite && raw > 0;
  final plan = _frPlan(
    () => rust_failure.failureEpochPlan(
      hasNum: raw is num,
      value: raw is num ? raw.toDouble() : 0,
    ),
  );
  final value = _frEpochPlan(plan, expectValue: expect);
  if (expect && value != raw.round()) {
    throw FailureRecoveryPlanError('epoch plan mismatch');
  }
  return value;
}

UsageLimitInfo? _usageLimit(Object? raw) {
  if (raw is! Map) return null;
  final suggestions = <ModelSuggestion>[];
  final listed = raw['suggestions'];
  if (listed is List) {
    for (final item in listed) {
      if (item is! Map) continue;
      final model = item['model'];
      if (model is! String || model.isEmpty) continue;
      final label = item['label'];
      final note = item['note'];
      final provider = item['provider'];
      suggestions.add(
        ModelSuggestion(
          model: model,
          label: label is String && label.isNotEmpty ? label : model,
          provider: provider is String && provider.isNotEmpty ? provider : null,
          note: note is String ? note : '',
        ),
      );
    }
  }
  final credits = raw['credits'];
  final action = credits is Map ? credits['action'] : null;
  final credit = _credits(action);
  if (suggestions.isEmpty && credit == null) return null;
  return UsageLimitInfo(suggestions: suggestions, credits: credit);
}

String? _credits(Object? action) {
  const allowed = {'use_credits', 'add_credits', 'add_credits_and_keep_going'};
  return action is String && allowed.contains(action) ? action : null;
}

String? providerSettingsUrl(String? provider) {
  return switch (provider?.toLowerCase()) {
    'openrouter' => 'https://openrouter.ai/settings/privacy',
    'nous' => 'https://portal.nousresearch.com',
    _ => null,
  };
}

int? scheduledRetryDelayMs(int? resetsAtSeconds, int nowMs) {
  final plan = _frPlan(
    () => rust_failure.scheduledRetryDelayPlan(
      hasResets: resetsAtSeconds != null,
      resetsAt: (resetsAtSeconds ?? 0).toDouble(),
      nowMs: nowMs.toDouble(),
    ),
  );
  final expected = resetsAtSeconds == null
      ? null
      : resetsAtSeconds * 1000 - nowMs;
  final expectedDelay =
      expected != null && expected > 0 && expected <= kMaxTimerDelayMs
      ? expected
      : null;
  if (plan.isEmpty) {
    if (expectedDelay != null) {
      throw FailureRecoveryPlanError('retry delay plan mismatch');
    }
    return null;
  }
  final v = plan.length == 1 ? plan.first : double.nan;
  if (!v.isFinite || v != expectedDelay?.toDouble()) {
    throw FailureRecoveryPlanError('retry delay plan mismatch');
  }
  return v.toInt();
}

String formatResetClock(int resetsAtSeconds) {
  final at = DateTime.fromMillisecondsSinceEpoch(
    resetsAtSeconds * 1000,
    isUtc: false,
  );
  final hour = at.hour.toString().padLeft(2, '0');
  final minute = at.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

bool showsDiagnostics(FailureSurface? surface) =>
    surface?.code != 'usage_window';

FailureActions actionsFor(FailureSurface? surface, {required int nowMs}) {
  // Indices into kFailureLayers / kKnownFailureCodes order (see the
  // index-contract comments on those sets); -1 when unknown. Only
  // flags/indices/numbers cross to Rust, never the text itself.
  final plan = _frPlan(
    () => rust_failure.failureActionsPlan(
      hasSurface: surface != null,
      layerIndex: surface == null
          ? -1
          : kFailureLayers.toList(growable: false).indexOf(surface.layer),
      codeIndex: surface == null
          ? -1
          : kKnownFailureCodes.toList(growable: false).indexOf(surface.code),
      isFreeTierPrefix: surface?.code.startsWith('free_tier_') ?? false,
      retryable: surface?.retryable ?? true,
      authIsOauth: surface?.authKind == 'oauth',
      hasProvider: surface?.provider != null,
      hasProviderUrl: providerSettingsUrl(surface?.provider) != null,
      hasResets: surface?.resetsAt != null,
      resetsAt: (surface?.resetsAt ?? 0).toDouble(),
      usageState: surface?.usageLimit == null
          ? 0
          : surface!.usageLimit!.suggestions.isEmpty
          ? 1
          : 2,
      creditsIsUseCredits: surface?.usageLimit?.credits == 'use_credits',
      nowMs: nowMs.toDouble(),
    ),
  );
  if (plan.length != 2 ||
      plan.any(
        (index) => index < -1 || index >= RecoveryAction.values.length,
      ) ||
      (plan[0] >= 0 && plan[0] == plan[1]) ||
      (plan[0] < 0 && plan[1] >= 0) ||
      (surface == null &&
          (plan[0] != RecoveryAction.retry.index || plan[1] != -1)) ||
      (surface?.code == 'SESSION_OWNER_UNCONFIRMED' &&
          (plan[0] != -1 || plan[1] != -1))) {
    throw FailureRecoveryPlanError('failure actions plan mismatch');
  }
  RecoveryAction? action(int index) =>
      index < 0 ? null : RecoveryAction.values[index];
  return FailureActions(action(plan[0]), action(plan[1]));
}

class RecoveryHost {
  const RecoveryHost({
    this.retry = true,
    this.compress = true,
    this.switchModel = true,
    this.newSession = true,
    this.edit = true,
  });

  final bool retry;
  final bool compress;
  final bool switchModel;
  final bool newSession;
  final bool edit;

  static const chat = RecoveryHost();

  bool allows(RecoveryAction action) {
    return switch (action) {
      RecoveryAction.retry || RecoveryAction.retryAtReset => retry,
      RecoveryAction.compress => compress,
      RecoveryAction.chooseModel ||
      RecoveryAction.switchToModel ||
      RecoveryAction.switchProvider ||
      RecoveryAction.openModelSettings => switchModel,
      RecoveryAction.startNewSession => newSession,
      RecoveryAction.editMessage || RecoveryAction.continueReply => edit,
      _ => false,
    };
  }
}

class PresentedRecovery {
  const PresentedRecovery({
    required this.primary,
    required this.secondary,
    required this.omittedExternal,
    this.suggestion,
  });

  final RecoveryAction? primary;
  final RecoveryAction? secondary;

  /// A Desktop action was dropped because this client cannot perform it.
  final bool omittedExternal;
  final ModelSuggestion? suggestion;
}

PresentedRecovery presentRecovery(
  FailureSurface? surface, {
  required int nowMs,
  RecoveryHost host = RecoveryHost.chat,
}) {
  final raw = actionsFor(surface, nowMs: nowMs);
  final primaryOk = raw.primary != null && host.allows(raw.primary!);
  final secondaryOk = raw.secondary != null && host.allows(raw.secondary!);
  final RecoveryAction? primary;
  final RecoveryAction? secondary;
  if (primaryOk) {
    primary = raw.primary;
    secondary = secondaryOk ? raw.secondary : null;
  } else if (secondaryOk) {
    primary = raw.secondary;
    secondary = null;
  } else {
    primary = null;
    secondary = null;
  }
  bool external(RecoveryAction? action) =>
      action != null && !host.allows(action);
  final suggestion = surface?.usageLimit?.suggestions.isNotEmpty == true
      ? surface!.usageLimit!.suggestions.first
      : null;
  return PresentedRecovery(
    primary: primary,
    secondary: secondary,
    omittedExternal: external(raw.primary) || external(raw.secondary),
    suggestion: primary == RecoveryAction.switchToModel ? suggestion : null,
  );
}

String formatErrorDiagnostics({
  required String errorText,
  FailureSurface? surface,
  String? provider,
  String? model,
  String? appVersion,
}) {
  final lines = <String>['\u2500\u2500 Hermes error details \u2500\u2500'];
  void add(String? line) {
    if (line != null && line.isNotEmpty) lines.add(line);
  }

  if (surface?.failedAt != null) {
    add(
      'time: ${DateTime.fromMillisecondsSinceEpoch(surface!.failedAt! * 1000, isUtc: true).toIso8601String()}',
    );
  }
  add(surface == null ? null : 'layer: ${redactSecrets(surface.layer)}');
  add(surface == null ? null : 'code: ${redactSecrets(surface.code)}');
  add(surface == null ? null : 'retryable: ${surface.retryable}');
  if (surface?.resetsAt != null) {
    add(
      'resets_at: ${DateTime.fromMillisecondsSinceEpoch(surface!.resetsAt! * 1000, isUtc: true).toIso8601String()}',
    );
  }
  final who = surface?.provider ?? provider;
  final which = surface?.model ?? model;
  // Redact per field BEFORE the label prefix: the keyed rule anchors at
  // line start, so 'error: api_key: x' would slip past it unredacted.
  add(who == null || who.isEmpty ? null : 'provider: ${redactSecrets(who)}');
  add(which == null || which.isEmpty ? null : 'model: ${redactSecrets(which)}');
  add(
    appVersion == null || appVersion.isEmpty
        ? null
        : 'app: ${redactSecrets(appVersion)}',
  );
  final trimmed = errorText.trim();
  if (trimmed.isNotEmpty) {
    // Cap before redacting: this runs in build(), and diagnostics are
    // for bug reports, not whole transcripts.
    const cap = 16 * 1024;
    // Redact a bounded window (cap + margin so a secret straddling the
    // cap is still whole), then cut the redacted text to the cap.
    final window = trimmed.length > cap * 2
        ? trimmed.substring(0, cap * 2)
        : trimmed;
    final redacted = redactSecrets(window);
    final capped = redacted.length > cap
        ? '${redacted.substring(0, cap)}\n[truncated]'
        : redacted;
    lines.add('error: $capped');
  }
  // Belt and braces: idempotent second pass over the joined text.
  return redactSecrets(lines.join('\n'));
}
