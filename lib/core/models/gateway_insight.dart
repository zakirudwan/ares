import '../../src/rust/api/insight_session.dart' as rust_is;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/service_strings.dart';

bool _rustIsInitStarted = false;
void _rustIsFallbackInit() {
  if (_rustIsInitStarted) return;
  _rustIsInitStarted = true;
  RustLib.init().catchError((Object _) {});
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
      final flags = rust_is.subagentFlagsCode(
        phase: phase.index,
        hasStatus: status != null,
        statusFailed: status == 'failed' || status == 'error',
        statusInterrupted: status == 'interrupted' || status == 'cancelled',
        statusCompleted: status == 'completed',
      );
      if (flags < 0 || flags > 15) throw StateError('decline');
      return flags;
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
      final text = value is String ? value : null;
      final code = rust_is.opaqueIdCode(
        isString: text != null,
        empty: text?.isEmpty ?? false,
        trimDiffers: text != null && text.trim() != text,
        dotOrDotdot: text == '.' || text == '..',
        hasControl: text != null && RegExp(r'[\x00-\x1f\x7f]').hasMatch(text),
        // Dart length is UTF-16 code units, matching the 512 cap.
        length: text?.length ?? 0,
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
    List<int>? eventPlan;
    try {
      final rawStatus = data['status'];
      final plan = rust_is.subagentEventPlan(
        isSubagentPrefix: eventType.startsWith('subagent.'),
        isCompleteEvent: eventType == 'subagent.complete',
        // Status counts only when it is a String.
        terminalStatus:
            rawStatus is String &&
            const {
              'completed',
              'failed',
              'error',
              'interrupted',
              'cancelled',
            }.contains(rawStatus),
        isLiveEvent: const {
          'subagent.thinking',
          'subagent.text',
          'subagent.tool',
        }.contains(eventType),
        eventPhaseCode: switch (eventType) {
          'subagent.spawn_requested' => 0,
          'subagent.thinking' => 2,
          'subagent.tool' => 3,
          'subagent.complete' => 4,
          _ => 1,
        },
      );
      // Validate the whole plan before acting on it.
      if (plan.length == 1 && plan.first == -1) {
        if (!eventType.startsWith('subagent.')) return null;
        throw StateError('decline');
      }
      if (plan.length != 3 ||
          (plan[0] != 0 && plan[0] != 1) ||
          plan[1] < 0 ||
          plan[1] > 4 ||
          (plan[2] != 0 && plan[2] != 1)) {
        throw StateError('decline');
      }
      eventPlan = plan;
    } catch (_) {
      _rustIsFallbackInit();
      eventPlan = null;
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
