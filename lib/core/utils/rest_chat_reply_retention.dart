import '../../src/rust/api/retention.dart' as rust_retention;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/background_report.dart' show BackgroundReportPlanError;
import 'chat_conversation_projection.dart';

bool _rustRetentionInitStarted = false;

void _noteRustRetentionFailure() {
  if (!_rustRetentionInitStarted) {
    _rustRetentionInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

String _idString(Map<String, dynamic> row) => row['id']?.toString() ?? '';

/// A successful SSE response is evidence even when a subsequent history GET
/// succeeds before persistence. A newer row is not evidence of correspondence;
/// retain the local transcript until an exact authoritative response ID matches.
class RestChatReplyRetention {
  final int? admissionFloor;
  List<Map<String, dynamic>>? _completedRows;
  int? _completedReplyId;

  RestChatReplyRetention.admit(
    List<Map<String, dynamic>> history, {
    required bool historyKnown,
  }) : admissionFloor = _admissionFloor(history, historyKnown: historyKnown);

  static int? _admissionFloor(
    List<Map<String, dynamic>> history, {
    required bool historyKnown,
  }) {
    try {
      final floor = rust_retention.retentionAdmissionFloor(
        ids: [for (final row in history) _idString(row)],
        historyKnown: historyKnown,
      );
      return floor < 0 ? null : floor.toInt();
    } on BackgroundReportPlanError {
      rethrow;
    } catch (_) {
      _noteRustRetentionFailure();
    }
    return historyKnown && history.every((row) => _id(row) != null)
        ? history.fold<int>(0, (floor, row) {
            final id = _id(row)!;
            return id > floor ? id : floor;
          })
        : null;
  }

  static int? _id(Map<String, dynamic> row) =>
      int.tryParse(row['id']?.toString() ?? '');

  bool get hasRetainedReply => _completedRows != null;

  void complete(List<Map<String, dynamic>> rows) {
    _completedRows = List.of(rows);
    _completedReplyId = null;
    // Only this response's own durable ID can authorise handover. The current
    // SSE contract supplies no such ID, so its receipt stays route-local.
    try {
      final plan = rust_retention.retentionReplyPlan(
        roles: [
          for (final row in rows)
            row['role'] is String ? row['role'] as String : '',
        ],
        ids: [for (final row in rows) _idString(row)],
        floor: admissionFloor?.toString() ?? '',
      );
      if (plan.length == 2 && plan[0].toInt() >= 0) {
        final reply = rows[plan[0].toInt()];
        if (buildConversationDisplayItems(
          messages: [reply],
          received: true,
        ).isNotEmpty) {
          _completedReplyId = plan[1].toInt();
        }
        return;
      }
      if (plan.length == 2) return;
    } on BackgroundReportPlanError {
      rethrow;
    } catch (_) {
      _noteRustRetentionFailure();
    }
    final lastAssistant = rows.lastIndexWhere(
      (row) => row['role'] == 'assistant' || row['role'] == 'agent',
    );
    if (lastAssistant < 0) return;
    final reply = rows[lastAssistant];
    final id = _id(reply);
    if (id != null &&
        (admissionFloor == null || id > admissionFloor!) &&
        buildConversationDisplayItems(
          messages: [reply],
          received: true,
        ).isNotEmpty) {
      _completedReplyId = id;
    }
  }

  List<Map<String, dynamic>> reconcile(List<Map<String, dynamic>> canonical) {
    final retained = _completedRows;
    if (retained == null) return canonical;
    final replyId = _completedReplyId;
    if (replyId != null &&
        buildConversationDisplayItems(
          messages: canonical.where((row) => _id(row) == replyId).toList(),
        ).any((row) => row['role'] == 'assistant')) {
      _completedRows = null;
      _completedReplyId = null;
      return canonical;
    }
    // Older pages can be prepended by identity without replacing the streamed
    // tail. Unknown-floor histories are deliberately not text-deduplicated.
    try {
      final plan = rust_retention.retentionPrefixPlan(
        canonicalIds: [for (final row in canonical) _idString(row)],
        retainedIds: [for (final row in retained) _idString(row)],
      );
      return [for (final index in plan) canonical[index.toInt()], ...retained];
    } on BackgroundReportPlanError {
      rethrow;
    } catch (_) {
      _noteRustRetentionFailure();
    }
    final ids = retained.map(_id).whereType<int>().toList()..sort();
    return [
      if (ids.isNotEmpty)
        ...canonical.where((row) => _id(row) != null && _id(row)! < ids.first),
      ...retained,
    ];
  }
}
