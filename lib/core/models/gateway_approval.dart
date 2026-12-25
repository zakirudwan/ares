import '../../src/rust/api/approval.dart' as rust_approval;

/// Rust approval plan failed or disagreed with fail-closed invariants.
/// Ingress must treat this as no approval, never as an approval.
final class GatewayApprovalPlanError extends StateError {
  GatewayApprovalPlanError(super.message);
}

T _gaPlan<T>(T Function() call) {
  try {
    return call();
  } on GatewayApprovalPlanError {
    rethrow;
  } catch (_) {
    throw GatewayApprovalPlanError('approval plan failed');
  }
}

enum GatewayApprovalChoice {
  once('once'),
  session('session'),
  always('always'),
  deny('deny');

  final String wireValue;

  const GatewayApprovalChoice(this.wireValue);

  static GatewayApprovalChoice? fromWireValue(String value) {
    for (final choice in values) {
      if (choice.wireValue == value) return choice;
    }
    return null;
  }
}

enum GatewayApprovalKind { command, access, network }

/// A command, folder or website approval emitted by the Hermes Desktop gateway.
///
/// The backend is authoritative about the available scopes. Android also
/// removes unsafe combinations defensively so a malformed event cannot expose
/// a permanent approval when Hermes says it is unavailable.
class GatewayApprovalRequest {
  final String command;
  final String description;
  final bool allowPermanent;
  final bool smartDenied;
  final List<GatewayApprovalChoice> choices;
  final String? runId;
  final String? requestId;
  // Preserve malformed generation values too: they must fail closed, not
  // silently downgrade to the legacy approval contract.
  final Object? executionGeneration;
  final bool canonicalControl;
  final GatewayApprovalKind kind;
  final String? folderPath;
  final String? folderAccess;
  final String? host;

  const GatewayApprovalRequest({
    required this.command,
    required this.description,
    required this.allowPermanent,
    required this.smartDenied,
    required this.choices,
    this.runId,
    this.requestId,
    this.executionGeneration,
    this.canonicalControl = false,
    this.kind = GatewayApprovalKind.command,
    this.folderPath,
    this.folderAccess,
    this.host,
  });

  factory GatewayApprovalRequest.fromEventData(Map<String, dynamic> data) {
    // Tier 9 (integrate23), classic twin of the nextgen judge:
    // decline outright (no approval) when a present flag is not a
    // bool, when a choice is a non-exact variant of a known choice
    // (' Always ', 'SESSION'), or when a non-string entry only
    // stringifies to a known choice. Each was silently read as
    // "not denied / not offered", and an all-variant choice list
    // fell back to the default set, widening the grant beyond
    // what the server offered. Unknown non-variant strings still
    // parse (forward compatibility); absent flags keep legacy
    // defaults.
    // Tier 10 (integrate24) F1: a present non-string kind/access/
    // prompt field only stringifies to a grant the user then
    // judges under the wrong card (a spoofed 'access' rendered
    // as a plain command); decline like the nextgen judge.
    for (final field in const [
      'kind',
      'access',
      'command',
      'description',
      'reason',
      'path',
      'host',
    ]) {
      if (data[field] != null && data[field] is! String) {
        throw GatewayApprovalPlanError('approval field not string: $field');
      }
    }
    // Tier 11 (integrate25) F1: allow_session joins the flag
    // decline (present non-bool, null included, like its twins),
    // and a present non-List choices declines instead of falling
    // back to the default set and widening the grant.
    for (final flag in const [
      'smart_denied',
      'allow_permanent',
      'allow_session',
    ]) {
      if (data.containsKey(flag) && data[flag] is! bool) {
        throw GatewayApprovalPlanError('approval flag not bool: $flag');
      }
    }
    final rawChoiceEntries = data['choices'];
    if (rawChoiceEntries != null && rawChoiceEntries is! List) {
      throw GatewayApprovalPlanError('approval choices not a list');
    }
    // Tier 11 F2: identity fields must be exact strings. A
    // toString-spoof (or number/map) run/request identity would
    // answer under an id nobody sent; a non-Map _run_event
    // declines instead of being indexed into. Absent/null keep
    // the legacy fallbacks below. prompt_id is exempt: a present
    // malformed canonical id already fails closed below
    // (requestId null, canonical, no legacy substitution, ingress
    // does not crash; rest_run_approval contract).
    for (final field in const ['run_id', 'request_id', 'server_request_id']) {
      if (data.containsKey(field)) {
        final value = data[field];
        if (value is! String || value.isEmpty) {
          throw GatewayApprovalPlanError(
            'approval identity not non-empty string: $field',
          );
        }
      }
    }
    final runEvent = data['_run_event'];
    if (runEvent != null && runEvent is! Map) {
      throw GatewayApprovalPlanError('approval _run_event not a map');
    }
    if (runEvent is Map && runEvent.containsKey('run_id')) {
      final runId = runEvent['run_id'];
      if (runId is! String || runId.isEmpty) {
        throw GatewayApprovalPlanError(
          'approval _run_event run_id not non-empty string',
        );
      }
    }
    if (rawChoiceEntries is List) {
      const knownChoices = {'once', 'session', 'always', 'deny'};
      for (final entry in rawChoiceEntries) {
        if (entry is String) {
          if (!knownChoices.contains(entry) &&
              knownChoices.contains(entry.trim().toLowerCase())) {
            throw GatewayApprovalPlanError('approval choice variant');
          }
        } else if (knownChoices.contains(
          entry.toString().trim().toLowerCase(),
        )) {
          throw GatewayApprovalPlanError('approval choice not a string');
        }
      }
    }
    final smartDenied = data['smart_denied'] == true;
    final allowPermanent = data['allow_permanent'] != false && !smartDenied;
    final rawChoices = data['choices'];
    final plan = _gaPlan(
      () => rust_approval.approvalChoicesPlan(
        rawChoices: rawChoices is List
            ? [for (final raw in rawChoices) raw.toString()]
            : const [],
        smartDenied: smartDenied,
        allowPermanentNotFalse: data['allow_permanent'] != false,
      ),
    );
    // Fail-closed invariants: plan flag matches Dart-computed
    // allowPermanent, codes in range and unique, deny always present,
    // smart-denied only once/deny, permanent never when disallowed.
    final codes = plan.length > 1 ? plan.skip(1).toList() : const <int>[];
    if (plan.length < 2 ||
        plan.first != (allowPermanent ? 1 : 0) ||
        codes.any((c) => c < 0 || c >= GatewayApprovalChoice.values.length) ||
        codes.toSet().length != codes.length ||
        !codes.contains(GatewayApprovalChoice.deny.index) ||
        (smartDenied &&
            codes.any(
              (c) =>
                  c != GatewayApprovalChoice.once.index &&
                  c != GatewayApprovalChoice.deny.index,
            )) ||
        (!allowPermanent &&
            codes.contains(GatewayApprovalChoice.always.index))) {
      throw GatewayApprovalPlanError('approval choices plan mismatch');
    }
    // No escalation beyond wire-offered choices (deny always allowed);
    // when wire offered none parseable, only the default set is allowed.
    final offered = <int>{
      if (rawChoices is List)
        for (final raw in rawChoices)
          if (GatewayApprovalChoice.fromWireValue(raw.toString()) != null)
            GatewayApprovalChoice.fromWireValue(raw.toString())!.index,
    };
    final allowed = offered.isEmpty
        ? const {0, 1, 2, 3}
        : {...offered, GatewayApprovalChoice.deny.index};
    if (codes.any((c) => !allowed.contains(c))) {
      throw GatewayApprovalPlanError('approval choices plan mismatch');
    }
    final choices = [
      for (final code in codes)
        if (!(data['allow_session'] == false &&
            GatewayApprovalChoice.values[code] ==
                GatewayApprovalChoice.session))
          GatewayApprovalChoice.values[code],
    ];
    final kindCode = _gaPlan(
      () => rust_approval.approvalKindCode(
        kind: data['kind'] is String ? data['kind'] as String : '',
      ),
    );
    final expectedKind = switch (data['kind']) {
      'access' => 1,
      'network' => 2,
      _ => 0,
    };
    if (kindCode != expectedKind) {
      throw GatewayApprovalPlanError('approval kind code mismatch');
    }
    final kind = GatewayApprovalKind.values[kindCode];
    final access = data['access'];
    final accessCode = _gaPlan(
      () => rust_approval.approvalFolderAccessCode(
        access: access is String ? access : '',
      ),
    );
    final expectedAccess = switch (access) {
      'read' => 1,
      'read_write' => 2,
      _ => 0,
    };
    if (accessCode != expectedAccess) {
      throw GatewayApprovalPlanError('approval access code mismatch');
    }
    final folderAccess = switch (accessCode) {
      1 => 'read',
      2 => 'read_write',
      _ => null,
    };

    return GatewayApprovalRequest(
      command: data['command']?.toString().trim() ?? '',
      description:
          data['description']?.toString().trim() ??
          data['reason']?.toString().trim() ??
          'Hermes wants to run a command.',
      allowPermanent: allowPermanent,
      smartDenied: smartDenied,
      choices: List.unmodifiable(choices),
      runId: data['run_id'] is String
          ? data['run_id'] as String
          : runEvent is Map && runEvent['run_id'] is String
          ? runEvent['run_id'] as String
          : null,
      // A present canonical identity must be a string. Do not crash ingress,
      // stringify malformed IDs, or substitute an unrelated legacy identity.
      requestId: data.containsKey('prompt_id')
          ? (data['prompt_id'] is String && (data['prompt_id'] as String).isNotEmpty
                ? data['prompt_id'] as String
                : null)
          : data['request_id'] is String
          ? data['request_id'] as String
          : data['server_request_id'] is String
          ? data['server_request_id'] as String
          : null,
      executionGeneration: data['execution_generation'],
      canonicalControl:
          data.containsKey('prompt_id') ||
          data.containsKey('execution_generation'),
      kind: kind,
      folderPath: data['path']?.toString().trim(),
      folderAccess: folderAccess,
      host: data['host']?.toString().trim(),
    );
  }
}
