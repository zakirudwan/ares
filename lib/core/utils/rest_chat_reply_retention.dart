import '../../src/rust/api/retention.dart' as rust_retention;
import '../models/background_report.dart' show BackgroundReportPlanError;
import 'android_prompt_context.dart' show AndroidPromptPlanError;
import 'chat_conversation_projection.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud.
final class RetentionPlanError extends StateError {
  RetentionPlanError(super.message);
}

T _retentionPlan<T>(T Function() call) {
  try {
    return call();
  } on RetentionPlanError {
    rethrow;
  } on BackgroundReportPlanError {
    rethrow;
  } on AndroidPromptPlanError {
    rethrow;
  } catch (err) {
    throw RetentionPlanError('retention plan failed: $err');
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
    final want = historyKnown && history.every((row) => _id(row) != null)
        ? history.fold<int>(0, (floor, row) {
            final id = _id(row)!;
            return id > floor ? id : floor;
          })
        : null;
    final floor = _retentionPlan(
      () => rust_retention.retentionAdmissionFloor(
        ids: [for (final row in history) _idString(row)],
        historyKnown: historyKnown,
      ),
    );
    if (floor != (want ?? -1)) {
      throw RetentionPlanError('admission floor mismatch: $floor');
    }
    return floor < 0 ? null : floor.toInt();
  }

  static int? _id(Map<String, dynamic> row) =>
      int.tryParse(row['id']?.toString() ?? '');

  bool get hasRetainedReply => _completedRows != null;

  void complete(List<Map<String, dynamic>> rows) {
    // Only this response's own durable ID can authorise handover. The current
    // SSE contract supplies no such ID, so its receipt stays route-local.
    // Validate the plan before mutating retained state.
    final plan = _retentionPlan(
      () => rust_retention.retentionReplyPlan(
        roles: [
          for (final row in rows)
            row['role'] is String ? row['role'] as String : '',
        ],
        ids: [for (final row in rows) _idString(row)],
        floor: admissionFloor?.toString() ?? '',
      ),
    );
    final lastAssistant = rows.lastIndexWhere(
      (row) => row['role'] == 'assistant' || row['role'] == 'agent',
    );
    int? wantId;
    if (lastAssistant >= 0) {
      final id = _id(rows[lastAssistant]);
      if (id != null && (admissionFloor == null || id > admissionFloor!)) {
        wantId = id;
      }
    }
    if (plan.length != 2 ||
        plan[0].toInt() != (wantId == null ? -1 : lastAssistant) ||
        plan[1].toInt() != (wantId ?? -1)) {
      throw RetentionPlanError('reply plan mismatch: $plan');
    }
    _completedRows = List.of(rows);
    _completedReplyId = null;
    if (wantId != null &&
        buildConversationDisplayItems(
          messages: [rows[lastAssistant]],
          received: true,
        ).isNotEmpty) {
      _completedReplyId = wantId;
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
    final plan = _retentionPlan(
      () => rust_retention.retentionPrefixPlan(
        canonicalIds: [for (final row in canonical) _idString(row)],
        retainedIds: [for (final row in retained) _idString(row)],
      ),
    );
    final ids = retained.map(_id).whereType<int>().toList()..sort();
    final want = [
      if (ids.isNotEmpty)
        for (var i = 0; i < canonical.length; i++)
          if (_id(canonical[i]) != null && _id(canonical[i])! < ids.first) i,
    ];
    if (plan.length != want.length) {
      throw RetentionPlanError('prefix plan length mismatch');
    }
    for (var i = 0; i < want.length; i++) {
      if (plan[i].toInt() != want[i]) {
        throw RetentionPlanError('prefix plan mismatch');
      }
    }
    return [for (final index in plan) canonical[index.toInt()], ...retained];
  }
}
