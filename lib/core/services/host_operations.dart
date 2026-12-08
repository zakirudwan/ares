/// Pure host, schedule and memory-graph rules. Wire calls live on
/// [WorkspaceTarget] in `remote_workspace.dart`.
library;

import '../../src/rust/api/host_operations.dart' as rust_host;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustHostInitStarted = false;

void _noteRustHostFailure() {
  if (!_rustHostInitStarted) {
    _rustHostInitStarted = true;
    RustLib.init().catchError((_) {});
  }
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
bool hostUpdateMayStart(HostUpdateEligibility eligibility) {
  try {
    return rust_host.hostMayStartCode(
          installMethod: eligibility.installMethod,
          canApply: eligibility.canApply,
          held: eligibility.held != null,
          updateAvailable: eligibility.updateAvailable,
        ) ==
        1;
  } catch (_) {
    _noteRustHostFailure();
  }
  return _hostUpdateMayStartOriginal(eligibility);
}

bool _hostUpdateMayStartOriginal(HostUpdateEligibility eligibility) =>
    eligibility.installMethod == 'git' &&
    eligibility.canApply &&
    eligibility.held == null &&
    eligibility.updateAvailable;

HostUpdateVerdict judgeHostUpdate({
  required String actionId,
  required bool running,
  required HostUpdateReceipt? receipt,
}) {
  try {
    final code = rust_host.hostVerdictCode(
      actionId: actionId,
      running: running,
      receiptActionId: receipt?.actionId,
      outcome: receipt?.outcome ?? '',
      followups: receipt?.followups.length ?? 0,
    );
    if (code >= 0 && code < HostUpdateVerdict.values.length) {
      return HostUpdateVerdict.values[code];
    }
  } catch (_) {
    _noteRustHostFailure();
  }
  return _judgeHostUpdateOriginal(
    actionId: actionId,
    running: running,
    receipt: receipt,
  );
}

HostUpdateVerdict _judgeHostUpdateOriginal({
  required String actionId,
  required bool running,
  required HostUpdateReceipt? receipt,
}) {
  if (receipt == null || receipt.actionId != actionId) {
    return running ? HostUpdateVerdict.pending : HostUpdateVerdict.unknown;
  }
  final owes = receipt.followups.isNotEmpty;
  return switch (receipt.outcome) {
    'running' => HostUpdateVerdict.pending,
    'success' => owes ? HostUpdateVerdict.partial : HostUpdateVerdict.success,
    'partial' => HostUpdateVerdict.partial,
    'failed' => HostUpdateVerdict.failed,
    'refused' => HostUpdateVerdict.refused,
    _ => HostUpdateVerdict.unknown,
  };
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
    try {
      final plan = rust_host.memoryEncodePlan(
        zoom: zoom,
        playback: playback,
        kind: kind,
        pinnedOnly: pinnedOnly,
      );
      if (plan.isNotEmpty && plan.first == '1' && plan.length == 2) {
        return plan[1];
      }
      if (plan.isNotEmpty && plan.first == '0') {
        throw const FormatException('Invalid memory layout');
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      _noteRustHostFailure();
    }
    return _encodeOriginal();
  }

  String _encodeOriginal() {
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
    try {
      final plan = rust_host.memoryDecodePlan(raw: raw);
      if (plan.isNotEmpty && plan.first == '1' && plan.length == 5) {
        return MemoryLayout(
          zoom: double.parse(plan[1]),
          playback: int.parse(plan[2]),
          kind: plan[3],
          pinnedOnly: plan[4] == '1',
        );
      }
      if (plan.isNotEmpty && plan.first == '0') {
        throw const FormatException('Invalid memory layout');
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      _noteRustHostFailure();
    }
    return _decodeOriginal(raw);
  }

  static MemoryLayout _decodeOriginal(String raw) {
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
  try {
    final plan = rust_host.toggleDeliveryPlan(current: current, id: id);
    if (plan.isNotEmpty && plan.first == '1' && plan.length == 2) {
      return plan[1];
    }
    if (plan.isNotEmpty && plan.first == '0') {
      throw const FormatException('Invalid delivery target');
    }
  } on FormatException {
    rethrow;
  } catch (_) {
    _noteRustHostFailure();
  }
  return _toggleDeliveryTargetOriginal(current, id);
}

String _toggleDeliveryTargetOriginal(String current, String id) {
  if (!_deliveryId.hasMatch(id)) {
    throw const FormatException('Invalid delivery target');
  }
  final selected = [
    for (final part in current.split(','))
      if (part.isNotEmpty) part,
  ];
  if (selected.any((part) => !_deliveryId.hasMatch(part))) {
    throw const FormatException('Invalid delivery target');
  }
  if (selected.contains(id)) {
    if (selected.length <= 1) return selected.join(',');
    selected.remove(id);
  } else {
    selected.add(id);
  }
  return selected.join(',');
}
