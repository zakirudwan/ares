/// Pure host, schedule and memory-graph rules. Wire calls live on
/// [WorkspaceTarget] in `remote_workspace.dart`.
library;

import '../../src/rust/api/host_operations.dart' as rust_host;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only the documented decline paths (non-ASCII decode,
/// out-of-i32 playback) where its semantics stay exact.
final class HostOperationsPlanError extends StateError {
  HostOperationsPlanError(super.message);
}

T _hostPlan<T>(T Function() call) {
  try {
    return call();
  } on HostOperationsPlanError {
    rethrow;
  } catch (err) {
    throw HostOperationsPlanError('host operations plan failed: $err');
  }
}

bool _hostBool(int code) {
  if (code != 0 && code != 1) {
    throw HostOperationsPlanError('host operations code invalid: $code');
  }
  return code == 1;
}

/// A matching receipt is the only success signal. Process liveness and a zero
/// exit code do not promote a missing or foreign receipt.
enum HostUpdateVerdict { pending, success, partial, failed, refused, unknown }

class HostUpdateReceipt {
  const HostUpdateReceipt({
    required this.actionId,
    required this.outcome,
    this.followups = const [],
  });

  final String? actionId;
  final String outcome;
  final List<String> followups;
}

class HostUpdateEligibility {
  const HostUpdateEligibility({
    required this.installMethod,
    required this.currentVersion,
    required this.behind,
    required this.updateAvailable,
    required this.canApply,
    required this.held,
    required this.message,
  });

  final String installMethod;
  final String currentVersion;
  final int? behind;
  final bool updateAvailable;
  final bool canApply;
  final String? held;
  final String? message;
}

/// In-place apply is only the gateway's own git install, and only when that
/// install is actually behind and not held.
bool hostUpdateMayStart(HostUpdateEligibility eligibility) => _hostBool(
  _hostPlan(
    () => rust_host.hostMayStartCode(
      installMethod: eligibility.installMethod,
      canApply: eligibility.canApply,
      held: eligibility.held != null,
      updateAvailable: eligibility.updateAvailable,
    ),
  ),
);

HostUpdateVerdict judgeHostUpdate({
  required String actionId,
  required bool running,
  required HostUpdateReceipt? receipt,
}) {
  final code = _hostPlan(
    () => rust_host.hostVerdictCode(
      actionId: actionId,
      running: running,
      receiptActionId: receipt?.actionId,
      outcome: receipt?.outcome ?? '',
      followups: receipt?.followups.length ?? 0,
    ),
  );
  if (code < 0 || code >= HostUpdateVerdict.values.length) {
    throw HostOperationsPlanError('host verdict code invalid: $code');
  }
  return HostUpdateVerdict.values[code];
}

/// View state only. Node labels, memory prose and identifiers are not encoded.
class MemoryLayout {
  const MemoryLayout({
    required this.zoom,
    required this.playback,
    required this.kind,
    required this.pinnedOnly,
  });

  static const zooms = <double>[1, 1.5, 2, 3, 4];
  static const kinds = {'all', 'skill', 'memory'};

  final double zoom;
  final int playback;
  final String kind;
  final bool pinnedOnly;

  String encode() {
    if (playback < -2147483648 || playback > 2147483647) {
      // i32 marshaling would corrupt the value; Dart validates plainly.
      return _encodeDecline();
    }
    final plan = _hostPlan(
      () => rust_host.memoryEncodePlan(
        zoom: zoom,
        playback: playback,
        kind: kind,
        pinnedOnly: pinnedOnly,
      ),
    );
    if (plan.length == 1 && plan.first == '0') {
      throw const FormatException('Invalid memory layout');
    }
    if (plan.length != 2 || plan.first != '1') {
      throw HostOperationsPlanError('memory encode plan malformed: $plan');
    }
    final parts = plan[1].split('|');
    if (plan[1].length > 32 ||
        parts.length != 5 ||
        parts[0] != 'HML1' ||
        double.tryParse(parts[1]) != zoom ||
        int.tryParse(parts[2]) != playback ||
        parts[3] != kind ||
        parts[4] != (pinnedOnly ? '1' : '0')) {
      throw HostOperationsPlanError('memory encode payload invalid: $plan');
    }
    return plan[1];
  }

  String _encodeDecline() {
    if (!zooms.contains(zoom) ||
        playback < 0 ||
        playback > 1000 ||
        !kinds.contains(kind)) {
      throw const FormatException('Invalid memory layout');
    }
    final code =
        'HML1|${zoom.toStringAsFixed(1)}|$playback|$kind|${pinnedOnly ? 1 : 0}';
    if (code.length > 32) throw const FormatException('Invalid memory layout');
    return code;
  }

  static MemoryLayout decode(String raw) {
    if (raw.codeUnits.any((c) => c < 0x21 && c != 0x20)) {
      // Dart tryParse trims tab/control whitespace in numeric fields;
      // Rust parse rejects it, so Dart decides plainly.
      return _decodeDecline(raw);
    }
    final plan = _hostPlan(() => rust_host.memoryDecodePlan(raw: raw));
    if (plan.length == 1 && plan.first == '-1') {
      // Decline: non-ASCII, Dart length/parse semantics stay exact.
      return _decodeDecline(raw);
    }
    if (plan.length == 1 && plan.first == '0') {
      throw const FormatException('Invalid memory layout');
    }
    if (plan.length != 5 || plan.first != '1') {
      throw HostOperationsPlanError('memory decode plan malformed: $plan');
    }
    final zoom = double.tryParse(plan[1]);
    final playback = int.tryParse(plan[2]);
    final rawParts = raw.split('|');
    if (zoom == null ||
        !zooms.contains(zoom) ||
        playback == null ||
        !kinds.contains(plan[3]) ||
        (plan[4] != '0' && plan[4] != '1') ||
        rawParts.length != 5 ||
        rawParts[0] != 'HML1' ||
        double.tryParse(rawParts[1]) != zoom ||
        int.tryParse(rawParts[2]) != playback ||
        rawParts[3] != plan[3] ||
        rawParts[4] != plan[4]) {
      throw HostOperationsPlanError('memory decode payload invalid: $plan');
    }
    return MemoryLayout(
      zoom: zoom,
      playback: playback,
      kind: plan[3],
      pinnedOnly: plan[4] == '1',
    );
  }

  static MemoryLayout _decodeDecline(String raw) {
    if (raw.length > 32 || raw.contains(' ')) {
      throw const FormatException('Invalid memory layout');
    }
    final parts = raw.split('|');
    if (parts.length != 5 || parts[0] != 'HML1') {
      throw const FormatException('Invalid memory layout');
    }
    final zoom = double.tryParse(parts[1]);
    final playback = int.tryParse(parts[2]);
    if (zoom == null ||
        !zooms.contains(zoom) ||
        playback == null ||
        !kinds.contains(parts[3]) ||
        (parts[4] != '0' && parts[4] != '1')) {
      throw const FormatException('Invalid memory layout');
    }
    return MemoryLayout(
      zoom: zoom,
      playback: playback,
      kind: parts[3],
      pinnedOnly: parts[4] == '1',
    );
  }
}

final _deliveryId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,40}$');

/// Comma-separated scheduler targets. The last remaining target stays selected.
String toggleDeliveryTarget(String current, String id) {
  final plan = _hostPlan(
    () => rust_host.toggleDeliveryPlan(current: current, id: id),
  );
  if (plan.length == 1 && plan.first == '0') {
    throw const FormatException('Invalid delivery target');
  }
  if (plan.length != 2 || plan.first != '1') {
    throw HostOperationsPlanError('toggle delivery plan malformed: $plan');
  }
  final parts = plan[1].split(',');
  final selected = [
    for (final part in current.split(','))
      if (part.isNotEmpty) part,
  ];
  final expected = [...selected];
  if (expected.contains(id)) {
    if (expected.length > 1) expected.remove(id);
  } else {
    expected.add(id);
  }
  if (parts.isEmpty ||
      parts.any((part) => !_deliveryId.hasMatch(part)) ||
      parts.join(',') != expected.join(',')) {
    throw HostOperationsPlanError('toggle delivery payload invalid: $plan');
  }
  return plan[1];
}
