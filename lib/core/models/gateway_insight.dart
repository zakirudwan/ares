import '../../src/rust/api/insight_session.dart' as rust_is;
import '../l10n/service_strings.dart';

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class GatewayInsightPlanError extends StateError {
  GatewayInsightPlanError(super.message);
}

T _insightPlan<T>(T Function() call) {
  try {
    return call();
  } on GatewayInsightPlanError {
    rethrow;
  } catch (_) {
    throw GatewayInsightPlanError('insight plan failed');
  }
}

int? _insightSafeInt(Object? value) =>
    value is num && value.isFinite && value.abs() <= 9007199254740991
    ? value.toInt()
    : null;

enum GatewayReasoningEventMode { append, replace }

class GatewayReasoningUpdate {
  static const _maxTextLength = 20000;

  final String text;
  final GatewayReasoningEventMode mode;
  final bool verbose;

  const GatewayReasoningUpdate({
    required this.text,
    required this.mode,
    required this.verbose,
  });

  static GatewayReasoningUpdate? fromGatewayEvent(
    String eventType,
    Map<String, dynamic> data,
  ) {
    if (eventType != 'reasoning.delta' && eventType != 'reasoning.available') {
      return null;
    }
    final text = _safeText(data['text']?.toString(), _maxTextLength);
    if (text == null) return null;
    return GatewayReasoningUpdate(
      text: text,
      mode: eventType == 'reasoning.available'
          ? GatewayReasoningEventMode.replace
          : GatewayReasoningEventMode.append,
      verbose: data['verbose'] == true,
    );
  }

  String applyTo(String current) {
    final combined = mode == GatewayReasoningEventMode.replace
        ? text
        : '$current$text';
    if (combined.length <= _maxTextLength) return combined;
    // Truncation replaces the 20000th UTF-16 unit with the ellipsis.
    return '${combined.substring(0, _maxTextLength - 1)}…';
  }

  static String? _safeText(String? value, int maxLength) {
    if (value == null) return null;
    final safe = value.replaceAll('\u0000', '');
    if (safe.trim().isEmpty) return null;
    return safe.length <= maxLength
        ? safe
        : '${safe.substring(0, maxLength - 1)}…';
  }
}

class GatewayInterimTransition {
  final String sealedText;
  final bool startsNewMessage;

  const GatewayInterimTransition({
    required this.sealedText,
    required this.startsNewMessage,
  });

  factory GatewayInterimTransition.resolve({
    required String currentText,
    required String interimText,
    required bool alreadyStreamed,
  }) {
    final safeInterim = interimText.replaceAll('\u0000', '');
    var sealed = currentText;
    if (safeInterim.isNotEmpty &&
        currentText != safeInterim &&
        !currentText.endsWith(safeInterim)) {
      if (!alreadyStreamed) {
        sealed = '$currentText$safeInterim';
      } else if (currentText.isEmpty || safeInterim.startsWith(currentText)) {
        sealed = safeInterim;
      }
    }
    return GatewayInterimTransition(
      sealedText: sealed,
      startsNewMessage: sealed.trim().isNotEmpty,
    );
  }
}

enum GatewayNoticeKind { background, review }

class GatewayNotice {
  static const _maxTextLength = 4000;
  static const _maxTaskIdLength = 120;

  final GatewayNoticeKind kind;
  final String text;
  final String? taskId;

  const GatewayNotice({required this.kind, required this.text, this.taskId});

  String get identity => '${kind.name}|${taskId ?? ''}|$text';

  String get title => switch (kind) {
    GatewayNoticeKind.background =>
      taskId == null
          ? serviceStrings.rel_svc_misc_background_task_completed
          : serviceStrings.rel_svc_misc_background_task_named_completed(
              taskId!,
            ),
    GatewayNoticeKind.review => serviceStrings.rel_svc_misc_hermes_review,
  };

  static GatewayNotice? fromGatewayEvent(
    String eventType,
    Map<String, dynamic> data,
  ) {
    if (eventType != 'background.complete' && eventType != 'review.summary') {
      return null;
    }
    final text = safeLine(data['text']?.toString(), _maxTextLength);
    if (text == null) return null;
    return GatewayNotice(
      kind: eventType == 'background.complete'
          ? GatewayNoticeKind.background
          : GatewayNoticeKind.review,
      text: text,
      taskId: eventType == 'background.complete'
          ? safeLine(data['task_id']?.toString(), _maxTaskIdLength)
          : null,
    );
  }

  static String? safeLine(String? value, int maxLength) {
    if (value == null) return null;
    final safe = value.replaceAll('\u0000', '').trim();
    if (safe.isEmpty) return null;
    return safe.length <= maxLength
        ? safe
        : '${safe.substring(0, maxLength - 1)}…';
  }
}

enum GatewayNotificationLevel { info, success, warning, error }

GatewayNotificationLevel _notificationLevel(String? level) {
  // 'warn' (not 'warning') is the warning level; anything else is info.
  return switch (level) {
    'success' => GatewayNotificationLevel.success,
    'warn' => GatewayNotificationLevel.warning,
    'error' => GatewayNotificationLevel.error,
    _ => GatewayNotificationLevel.info,
  };
}

class GatewayNotification {
  final String key;
  final String text;
  final GatewayNotificationLevel level;
  final Duration? ttl;

  const GatewayNotification({
    required this.key,
    required this.text,
    required this.level,
    this.ttl,
  });

  static GatewayNotification? fromEventData(Map<String, dynamic> data) {
    final text = GatewayNotice.safeLine(data['text']?.toString(), 1000);
    if (text == null) return null;
    final key =
        GatewayNotice.safeLine((data['key'] ?? data['id'])?.toString(), 120) ??
        'latest';
    final raw = data['ttl_ms'];
    // Tier 10 (integrate24) F3: a non-finite or >2^53 ttl_ms
    // threw in toInt() before the decline branch could run
    // (1e999 over JSON); it now declines to no ttl.
    final wantTtl = switch (raw) {
      int value when value > 0 && value <= 9007199254740991 => value,
      num value when value > 0 && value.isFinite && value <= 9007199254740991 =>
        value.toInt(),
      _ => null,
    };
    final plan = _insightPlan(
      () => rust_is.notificationTtlPlan(
        isNum: raw is num,
        value: raw is num ? raw.toDouble() : 0,
      ),
    );
    final int? ttlMs;
    if (plan.length == 1 && plan.first == -1) {
      final declineOk =
          raw is num &&
          raw > 0 &&
          (!raw.isFinite ||
              raw.abs() > 9007199254740992 ||
              raw.truncateToDouble() > 2147483647);
      if (!declineOk) {
        throw GatewayInsightPlanError('ttl decline w/o trigger');
      }
      ttlMs = wantTtl;
    } else if (plan.length == 1 && plan.first == 0) {
      if (wantTtl != null) {
        throw GatewayInsightPlanError('ttl plan mismatch');
      }
      ttlMs = null;
    } else if (plan.length == 2 && plan.first == 1) {
      if (plan[1] != wantTtl) {
        throw GatewayInsightPlanError('ttl plan mismatch');
      }
      ttlMs = plan[1];
    } else {
      throw GatewayInsightPlanError('ttl plan mismatch');
    }
    return GatewayNotification(
      key: key,
      text: text,
      level: _notificationLevel(data['level']?.toString()),
      ttl: ttlMs == null ? null : Duration(milliseconds: ttlMs),
    );
  }
}

enum GatewaySubagentPhase { requested, running, thinking, tool, completed }

class GatewaySubagentActivity {
  final String id;
  final String goal;
  final String? model;
  final String? detail;
  final GatewaySubagentPhase phase;
  final int? taskIndex;
  final int? taskCount;

  /// First durable reference is the immutable task-lineage anchor.
  final String? childSessionId;

  /// Latest advertised reference is only a candidate until history proves it.
  final String? latestChildSessionId;
  final String? delegationId;
  final String? parentId;
  final String? status;
  final String? livePreview;
  final String? previewKind;

  const GatewaySubagentActivity({
    required this.id,
    required this.goal,
    required this.phase,
    this.model,
    this.detail,
    this.taskIndex,
    this.taskCount,
    this.childSessionId,
    this.latestChildSessionId,
    this.delegationId,
    this.parentId,
    this.status,
    this.livePreview,
    this.previewKind,
  });

  int get _rustFlags {
    final complete = phase == GatewaySubagentPhase.completed;
    final want =
        (complete ? 1 : 0) |
        (status == 'failed' || status == 'error' ? 2 : 0) |
        (status == 'interrupted' || status == 'cancelled' ? 4 : 0) |
        (complete && (status == null || status == 'completed') ? 8 : 0);
    final flags = _insightPlan(
      () => rust_is.subagentFlagsCode(
        phase: phase.index,
        hasStatus: status != null,
        statusFailed: status == 'failed' || status == 'error',
        statusInterrupted: status == 'interrupted' || status == 'cancelled',
        statusCompleted: status == 'completed',
      ),
    );
    if (flags != want) {
      throw GatewayInsightPlanError('subagent flags mismatch');
    }
    return flags;
  }

  bool get isComplete => _rustFlags & 1 != 0;
  bool get failed => _rustFlags & 2 != 0;
  bool get interrupted => _rustFlags & 4 != 0;
  bool get succeeded => _rustFlags & 8 != 0;

  /// Opaque durable identifiers are validated losslessly, never trimmed,
  /// sanitised or truncated. They are not runtime subagent identifiers.
  static String? opaqueId(Object? value) {
    final want =
        value is String &&
            value.isNotEmpty &&
            value.length <= 512 &&
            value.trim() == value &&
            value != '.' &&
            value != '..' &&
            !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)
        ? value
        : null;
    final text = value is String ? value : null;
    final code = _insightPlan(
      () => rust_is.opaqueIdCode(
        isString: text != null,
        empty: text?.isEmpty ?? false,
        trimDiffers: text != null && text.trim() != text,
        dotOrDotdot: text == '.' || text == '..',
        hasControl: text != null && RegExp(r'[\x00-\x1f\x7f]').hasMatch(text),
        // Dart length is UTF-16 code units, matching the 512 cap.
        length: text?.length ?? 0,
      ),
    );
    if (code != (want != null ? 1 : 0)) {
      throw GatewayInsightPlanError('opaque id code mismatch');
    }
    return want;
  }

  /// Match only runtime identity or explicitly advertised durable aliases.
  /// Goals, task indexes and log paths are never identity evidence.
  bool matchesTask(GatewaySubagentActivity other) {
    if (id == other.id) return true;
    // Only null aliases are filtered: an empty-string alias on both
    // sides still matches (preserved original behaviour).
    final references = {childSessionId, latestChildSessionId}..remove(null);
    return references.isNotEmpty &&
        references.intersection({
          other.childSessionId,
          other.latestChildSessionId,
        }).isNotEmpty;
  }

  GatewaySubagentActivity merge(
    GatewaySubagentActivity next, {
    String? firstChildSessionId,
  }) {
    return GatewaySubagentActivity(
      id: id,
      goal: next.goal.isEmpty ? goal : next.goal,
      phase: isComplete ? phase : next.phase,
      status: isComplete ? status : next.status ?? status,
      childSessionId:
          firstChildSessionId ?? childSessionId ?? next.childSessionId,
      latestChildSessionId:
          next.latestChildSessionId ??
          next.childSessionId ??
          latestChildSessionId ??
          childSessionId,
      delegationId: delegationId ?? next.delegationId,
      parentId: parentId ?? next.parentId,
      livePreview: next.livePreview ?? livePreview,
      previewKind: next.livePreview == null ? previewKind : next.previewKind,
      model: next.model ?? model,
      detail: isComplete ? detail : next.detail ?? detail,
      taskIndex: next.taskIndex ?? taskIndex,
      taskCount: next.taskCount ?? taskCount,
    );
  }

  static GatewaySubagentActivity? fromGatewayEvent(
    String eventType,
    Map<String, dynamic> data,
  ) {
    final rawStatus = data['status'];
    final terminalStatus =
        rawStatus is String &&
        const {
          'completed',
          'failed',
          'error',
          'interrupted',
          'cancelled',
        }.contains(rawStatus);
    final isLive = const {
      'subagent.thinking',
      'subagent.text',
      'subagent.tool',
    }.contains(eventType);
    final phaseCode = switch (eventType) {
      'subagent.spawn_requested' => 0,
      'subagent.thinking' => 2,
      'subagent.tool' => 3,
      'subagent.complete' => 4,
      _ => 1,
    };
    final plan = _insightPlan(
      () => rust_is.subagentEventPlan(
        isSubagentPrefix: eventType.startsWith('subagent.'),
        isCompleteEvent: eventType == 'subagent.complete',
        terminalStatus: terminalStatus,
        isLiveEvent: isLive,
        eventPhaseCode: phaseCode,
      ),
    );
    if (!eventType.startsWith('subagent.')) {
      if (!(plan.length == 1 && plan.first == -1)) {
        throw GatewayInsightPlanError('subagent event plan mismatch');
      }
      return null;
    }
    final terminalWant = eventType == 'subagent.complete' || terminalStatus;
    final wantPlan = [
      terminalWant ? 1 : 0,
      terminalWant ? 4 : phaseCode,
      isLive ? 1 : 0,
    ];
    if (plan.length != 3 ||
        plan[0] != wantPlan[0] ||
        plan[1] != wantPlan[1] ||
        plan[2] != wantPlan[2]) {
      throw GatewayInsightPlanError('subagent event plan mismatch');
    }
    final eventPlan = plan;
    final childId = opaqueId(data['child_session_id']);
    final delegationId = opaqueId(data['delegation_id']);
    final id =
        opaqueId(data['subagent_id']) ??
        childId ??
        '${delegationId ?? 'task'}-${data['task_index'] ?? 0}';
    final goal = GatewayNotice.safeLine(data['goal']?.toString(), 500) ?? '';
    final status = data['status'] is String ? data['status'] as String : null;
    final terminal = eventPlan[0] == 1;
    final detail = GatewayNotice.safeLine(
      (data['summary'] ??
              data['text'] ??
              data['tool_preview'] ??
              data['tool_name'])
          ?.toString(),
      1000,
    );
    return GatewaySubagentActivity(
      id: id,
      goal: goal,
      childSessionId: childId,
      delegationId: delegationId,
      parentId: opaqueId(data['parent_id']),
      status: terminal ? status ?? 'completed' : status,
      livePreview: eventPlan[2] == 1
          ? GatewayNotice.safeLine(
              (data['text'] ?? data['tool_preview'])?.toString(),
              4000,
            )
          : null,
      previewKind: eventType,
      model: GatewayNotice.safeLine(data['model']?.toString(), 120),
      detail: detail,
      // Tier 10 F3: non-num/non-finite/>2^53 indices are absent,
      // never a cast/toInt throw on a display-only counter.
      taskIndex: _insightSafeInt(data['task_index']),
      taskCount: _insightSafeInt(data['task_count']),
      phase: GatewaySubagentPhase.values[eventPlan[1]],
    );
  }
}
