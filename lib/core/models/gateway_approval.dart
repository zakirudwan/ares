import '../../src/rust/api/approval.dart' as rust_approval;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustApprovalInitStarted = false;

void _initRustApproval() {
  if (!_rustApprovalInitStarted) {
    _rustApprovalInitStarted = true;
    RustLib.init().catchError((_) {});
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
    var allowPermanent = data['allow_permanent'] != false && !smartDenied;
    final rawChoices = data['choices'];
    List<GatewayApprovalChoice>? choices;
    try {
      final plan = rust_approval.approvalChoicesPlan(
        rawChoices: rawChoices is List
            ? [for (final raw in rawChoices) raw.toString()]
            : const [],
        smartDenied: smartDenied,
        allowPermanentNotFalse: data['allow_permanent'] != false,
      );
      if (plan.length > 1) {
        allowPermanent = plan.first == 1;
        choices = [
          for (final code in plan.skip(1)) GatewayApprovalChoice.values[code],
        ];
      }
    } catch (_) {
      _initRustApproval();
    }
    choices ??= _choicesDart(data, smartDenied, allowPermanent);

    GatewayApprovalKind kind;
    try {
      kind =
          GatewayApprovalKind.values[rust_approval.approvalKindCode(
            kind: data['kind'] is String ? data['kind'] as String : '',
          )];
    } catch (_) {
      _initRustApproval();
      kind = switch (data['kind']) {
        'access' => GatewayApprovalKind.access,
        'network' => GatewayApprovalKind.network,
        _ => GatewayApprovalKind.command,
      };
    }
    final access = data['access'];
    String? folderAccess;
    try {
      folderAccess = switch (rust_approval.approvalFolderAccessCode(
        access: access is String ? access : '',
      )) {
        1 => 'read',
        2 => 'read_write',
        _ => null,
      };
    } catch (_) {
      _initRustApproval();
      folderAccess = access == 'read' || access == 'read_write'
          ? access as String
          : null;
    }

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

  static List<GatewayApprovalChoice> _choicesDart(
    Map<String, dynamic> data,
    bool smartDenied,
    bool allowPermanent,
  ) {
    final rawChoices = data['choices'];
    final parsedChoices = <GatewayApprovalChoice>[];
    if (rawChoices is List) {
      for (final rawChoice in rawChoices) {
        final choice = GatewayApprovalChoice.fromWireValue(
          rawChoice.toString(),
        );
        if (choice != null && !parsedChoices.contains(choice)) {
          parsedChoices.add(choice);
        }
      }
    }
    final choices = parsedChoices.isEmpty
        ? smartDenied
              ? <GatewayApprovalChoice>[
                  GatewayApprovalChoice.once,
                  GatewayApprovalChoice.deny,
                ]
              : allowPermanent
              ? <GatewayApprovalChoice>[
                  GatewayApprovalChoice.once,
                  GatewayApprovalChoice.session,
                  GatewayApprovalChoice.always,
                  GatewayApprovalChoice.deny,
                ]
              : <GatewayApprovalChoice>[
                  GatewayApprovalChoice.once,
                  GatewayApprovalChoice.session,
                  GatewayApprovalChoice.deny,
                ]
        : parsedChoices.where((choice) {
            if (smartDenied) {
              return choice == GatewayApprovalChoice.once ||
                  choice == GatewayApprovalChoice.deny;
            }
            if (!allowPermanent && choice == GatewayApprovalChoice.always) {
              return false;
            }
            return true;
          }).toList();
    if (!choices.contains(GatewayApprovalChoice.deny)) {
      choices.add(GatewayApprovalChoice.deny);
    }
    return choices;
  }
}
