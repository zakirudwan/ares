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
      for (final code in codes) GatewayApprovalChoice.values[code],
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
      runId:
          data['run_id']?.toString() ??
          data['_run_event']?['run_id']?.toString(),
      // A present canonical identity must be a string. Do not crash ingress,
      // stringify malformed IDs, or substitute an unrelated legacy identity.
      requestId: data.containsKey('prompt_id')
          ? (data['prompt_id'] is String ? data['prompt_id'] as String : null)
          : data['request_id']?.toString() ??
                data['server_request_id']?.toString(),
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
