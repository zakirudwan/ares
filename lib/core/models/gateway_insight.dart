import '../../src/rust/api/insight_session.dart' as rust_is;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/service_strings.dart';

bool _rustIsInitStarted = false;
void _rustIsFallbackInit() {
  if (_rustIsInitStarted) return;
  _rustIsInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

String? _rustSafeText(String? value, int maxLength, bool trim) {
  try {
    final plan = rust_is.insightSafeTextPlan(
      hasValue: value != null,
      value: value ?? '',
      maxLength: maxLength,
      trim: trim,
    );
    if (plan.first == '-1') throw StateError('decline');
    return plan.first == '1' ? plan[1] : null;
  } catch (_) {
    _rustIsFallbackInit();
    rethrow;
  }
}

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
    int? eventCode;
    try {
      eventCode = rust_is.reasoningEventCode(event: eventType);
    } catch (_) {
      _rustIsFallbackInit();
    }
    if (eventCode == -1 ||
        (eventCode == null &&
            eventType != 'reasoning.delta' &&
            eventType != 'reasoning.available')) {
      return null;
    }
    final text = _safeText(data['text']?.toString(), _maxTextLength);
    if (text == null) return null;
    return GatewayReasoningUpdate(
      text: text,
      mode: (eventCode ?? (eventType == 'reasoning.available' ? 1 : 0)) == 1
          ? GatewayReasoningEventMode.replace
          : GatewayReasoningEventMode.append,
      verbose: data['verbose'] == true,
    );
  }

  String applyTo(String current) {
    try {
      final plan = rust_is.reasoningApplyPlan(
        mode: mode.index,
        current: current,
        text: text,
      );
      if (plan.first == '1') return plan[1];
      throw StateError('decline');
    } catch (_) {
      _rustIsFallbackInit();
    }
    final combined = mode == GatewayReasoningEventMode.replace
        ? text
        : '$current$text';
    if (combined.length <= _maxTextLength) return combined;
    return '${combined.substring(0, _maxTextLength - 1)}…';
  }

  static String? _safeText(String? value, int maxLength) {
    try {
      return _rustSafeText(value, maxLength, false);
    } catch (_) {}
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
    try {
      final plan = rust_is.interimTransitionPlan(
        current: currentText,
        interim: interimText,
        alreadyStreamed: alreadyStreamed,
      );
      if (plan.first == '1') {
        return GatewayInterimTransition(
          sealedText: plan[1],
          startsNewMessage: plan[2] == '1',
        );
      }
      throw StateError('decline');
    } catch (_) {
      _rustIsFallbackInit();
    }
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
    int? noticeCode;
    try {
      noticeCode = rust_is.noticeEventCode(event: eventType);
    } catch (_) {
      _rustIsFallbackInit();
    }
    if (noticeCode == -1 ||
        (noticeCode == null &&
            eventType != 'background.complete' &&
            eventType != 'review.summary')) {
      return null;
    }
    final text = safeLine(data['text']?.toString(), _maxTextLength);
    if (text == null) return null;
    return GatewayNotice(
      kind: (noticeCode ?? (eventType == 'background.complete' ? 0 : 1)) == 0
          ? GatewayNoticeKind.background
          : GatewayNoticeKind.review,
      text: text,
      taskId: (noticeCode ?? (eventType == 'background.complete' ? 0 : 1)) == 0
          ? safeLine(data['task_id']?.toString(), _maxTaskIdLength)
          : null,
    );
  }

  static String? safeLine(String? value, int maxLength) {
    try {
      return _rustSafeText(value, maxLength, true);
    } catch (_) {}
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
  try {
    return GatewayNotificationLevel.values[rust_is.notificationLevelCode(
      level: level ?? '',
    )];
  } catch (_) {
    _rustIsFallbackInit();
  }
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
    int? ttlMs;
    try {
      final raw = data['ttl_ms'];
      final plan = rust_is.notificationTtlPlan(
        isNum: raw is num,
        value: raw is num ? raw.toDouble() : 0,
      );
      if (plan.first == -1) throw StateError('decline');
      ttlMs = plan.first == 1 ? plan[1] : null;
    } catch (_) {
      _rustIsFallbackInit();
      ttlMs = switch (data['ttl_ms']) {
        int value when value > 0 => value,
        num value when value > 0 => value.toInt(),
        _ => null,
      };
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

  int? get _rustFlags {
    try {
      return rust_is.subagentFlagsCode(
        phase: phase.index,
        hasStatus: status != null,
        status: status ?? '',
      );
    } catch (_) {
      _rustIsFallbackInit();
      return null;
    }
  }

  bool get isComplete => _rustFlags != null
      ? _rustFlags! & 1 != 0
      : phase == GatewaySubagentPhase.completed;
  bool get failed => _rustFlags != null
      ? _rustFlags! & 2 != 0
      : status == 'failed' || status == 'error';
  bool get interrupted => _rustFlags != null
      ? _rustFlags! & 4 != 0
      : status == 'interrupted' || status == 'cancelled';
  bool get succeeded => _rustFlags != null
      ? _rustFlags! & 8 != 0
      : isComplete && (status == null || status == 'completed');

  /// Opaque durable identifiers are validated losslessly, never trimmed,
  /// sanitised or truncated. They are not runtime subagent identifiers.
  static String? opaqueId(Object? value) {
    try {
      final code = rust_is.opaqueIdCode(
        isString: value is String,
        value: value is String ? value : '',
      );
      if (code == 1) return value as String;
      if (code == 0) return null;
      throw StateError('decline');
    } catch (_) {
      _rustIsFallbackInit();
    }
    if (value is! String ||
        value.isEmpty ||
        value.length > 512 ||
        value.trim() != value ||
        value == '.' ||
        value == '..' ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
      return null;
    }
    return value;
  }

  /// Match only runtime identity or explicitly advertised durable aliases.
  /// Goals, task indexes and log paths are never identity evidence.
  bool matchesTask(GatewaySubagentActivity other) {
    try {
      return rust_is.subagentMatchesCode(
            aId: id,
            bId: other.id,
            aChild: childSessionId ?? '',
            aLatest: latestChildSessionId ?? '',
            bChild: other.childSessionId ?? '',
            bLatest: other.latestChildSessionId ?? '',
          ) ==
          1;
    } catch (_) {
      _rustIsFallbackInit();
    }
    if (id == other.id) return true;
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
    List<int>? eventPlan;
    try {
      final rawStatus = data['status'];
      eventPlan = rust_is.subagentEventPlan(
        event: eventType,
        hasStatus: rawStatus is String,
        status: rawStatus is String ? rawStatus : '',
      );
      if (eventPlan.first == -1) return null;
    } catch (_) {
      _rustIsFallbackInit();
    }
    if (eventPlan == null && !eventType.startsWith('subagent.')) return null;
    final childId = opaqueId(data['child_session_id']);
    final delegationId = opaqueId(data['delegation_id']);
    final id =
        opaqueId(data['subagent_id']) ??
        childId ??
        '${delegationId ?? 'task'}-${data['task_index'] ?? 0}';
    final goal = GatewayNotice.safeLine(data['goal']?.toString(), 500) ?? '';
    final status = data['status'] is String ? data['status'] as String : null;
    final terminal = eventPlan != null
        ? eventPlan[0] == 1
        : eventType == 'subagent.complete' ||
              const {
                'completed',
                'failed',
                'error',
                'interrupted',
                'cancelled',
              }.contains(status);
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
      livePreview:
          (eventPlan != null
              ? eventPlan[2] == 1
              : const {
                  'subagent.thinking',
                  'subagent.text',
                  'subagent.tool',
                }.contains(eventType))
          ? GatewayNotice.safeLine(
              (data['text'] ?? data['tool_preview'])?.toString(),
              4000,
            )
          : null,
      previewKind: eventType,
      model: GatewayNotice.safeLine(data['model']?.toString(), 120),
      detail: detail,
      taskIndex: (data['task_index'] as num?)?.toInt(),
      taskCount: (data['task_count'] as num?)?.toInt(),
      phase: eventPlan != null
          ? GatewaySubagentPhase.values[eventPlan[1]]
          : terminal
          ? GatewaySubagentPhase.completed
          : switch (eventType) {
              'subagent.spawn_requested' => GatewaySubagentPhase.requested,
              'subagent.thinking' => GatewaySubagentPhase.thinking,
              'subagent.tool' => GatewaySubagentPhase.tool,
              'subagent.complete' => GatewaySubagentPhase.completed,
              _ => GatewaySubagentPhase.running,
            },
    );
  }
}
