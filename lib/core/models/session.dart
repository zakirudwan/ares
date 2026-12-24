import '../../src/rust/api/insight_session.dart' as rust_is;
import '../utils/android_prompt_context.dart';

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class SessionPlanError extends StateError {
  SessionPlanError(super.message);
}

T _sessionPlan<T>(T Function() call) {
  try {
    return call();
  } on SessionPlanError {
    rethrow;
  } catch (_) {
    throw SessionPlanError('session plan failed');
  }
}

final class _SessionDecline implements Exception {
  const _SessionDecline();
}

/// How recently a session must have been touched to count as live when the
/// Gateway does not report `is_active` itself.
///
/// Mirrors the Hermes dashboard's session-liveness window (`_ACTIVE_WINDOW_S`
/// in its sessions router): an un-ended session whose `last_active` is older
/// than this is idle, not running. While a turn is in flight the agent stamps
/// `last_active` at least once a minute, so the window cannot miss live work.
const double kSessionActiveWindowSeconds = 300;

/// Session model matching the Gateway API Server response format.
class Session {
  final String id;
  final String title;
  final String model;
  final String source;
  final int messageCount;

  /// Optional aggregate usage from the list. Missing is not zero.
  final int? totalTokens;
  final double? costUsd;

  /// Whether the payload supplied a valid count, rather than a display fallback.
  final bool hasKnownMessageCount;

  /// Raw preview evidence survives presentation-only client-note stripping.
  final bool hasContentPreview;
  final bool isActive;
  final String preview;
  final double startedAt;
  final double? endedAt;

  /// Most recent activity, in seconds since the epoch.
  ///
  /// The Gateway sends `last_active`; older gateways may not, so the parser
  /// falls back to [startedAt]. Every date grouping and "Recent" filter in
  /// the Chats browser ranks by this value.
  final double lastActive;

  /// Whether the chat is pinned. This is the server-owned `sessions.pinned`
  /// flag shared with Hermes Desktop and every other client of the host.
  final bool pinned;

  /// Whether the payload reported [pinned] at all. Dashboard search hits and
  /// gateways older than synced pins omit it, so their `false` means
  /// "unknown": such rows must not offer Pin or claim to be unpinned.
  final bool pinKnown;

  /// The stable root id of a compressed conversation whose visible id is its
  /// latest continuation. A pin written on either id covers the lineage.
  final String? lineageRootId;

  /// Whether the Gateway archived the session.
  final bool archived;

  /// Whether this session exists only as a client-side draft.
  ///
  /// Recovery v2 may call `session.open`, so it is safe only before the first
  /// server session exists. Sessions parsed from the Gateway always keep this
  /// false and must use the exact-session legacy submit transport.
  final bool isLocalDraft;

  /// The gateway's shared read state (`SessionDB.session_unread`): set when a
  /// client marked the chat unread, or it had activity after a client last
  /// marked it read. False from gateways that don't track it.
  final bool unread;

  /// The shared read watermark (`last_read_at`, epoch seconds); null when the
  /// gateway doesn't track it, zero for an explicit mark-unread.
  final double? lastReadAt;

  const Session({
    required this.id,
    required this.title,
    required this.model,
    required this.source,
    required this.messageCount,
    this.totalTokens,
    this.costUsd,
    this.hasKnownMessageCount = true,
    this.hasContentPreview = false,
    required this.isActive,
    required this.preview,
    required this.startedAt,
    this.endedAt,
    this.lastActive = 0,
    this.pinned = false,
    this.pinKnown = true,
    this.lineageRootId,
    this.archived = false,
    this.isLocalDraft = false,
    this.unread = false,
    this.lastReadAt,
  });

  /// Presentation-only suppression of empty untitled cron rows.
  bool get isUntitledCronShell {
    final want =
        source == 'cron' &&
        hasKnownMessageCount &&
        messageCount == 0 &&
        !hasContentPreview &&
        preview.trim().isEmpty &&
        (title.isEmpty || title == 'Untitled');
    final code = _sessionPlan(
      () => rust_is.untitledCronCode(
        sourceIsCron: source == 'cron',
        knownCount: hasKnownMessageCount,
        messageCount: messageCount,
        hasPreview: hasContentPreview,
        previewTrimEmpty: preview.trim().isEmpty,
        titleEmptyOrUntitled: title.isEmpty || title == 'Untitled',
      ),
    );
    if (code != (want ? 1 : 0)) {
      throw SessionPlanError('untitled cron code mismatch');
    }
    return want;
  }

  /// Replaces the title without losing the list's richer activity metadata.
  Session withTitle(String title) => Session(
    id: id,
    title: title,
    model: model,
    source: source,
    messageCount: messageCount,
    totalTokens: totalTokens,
    costUsd: costUsd,
    hasKnownMessageCount: hasKnownMessageCount,
    hasContentPreview: hasContentPreview,
    isActive: isActive,
    preview: preview,
    startedAt: startedAt,
    endedAt: endedAt,
    lastActive: lastActive,
    pinned: pinned,
    pinKnown: pinKnown,
    lineageRootId: lineageRootId,
    archived: archived,
    isLocalDraft: isLocalDraft,
    unread: unread,
    lastReadAt: lastReadAt,
  );

  /// Replaces only the server archive flag, retaining rich list metadata.
  Session withArchived(bool archived) => Session(
    id: id,
    title: title,
    model: model,
    source: source,
    messageCount: messageCount,
    totalTokens: totalTokens,
    costUsd: costUsd,
    hasKnownMessageCount: hasKnownMessageCount,
    hasContentPreview: hasContentPreview,
    isActive: isActive,
    preview: preview,
    startedAt: startedAt,
    endedAt: endedAt,
    lastActive: lastActive,
    pinned: pinned,
    pinKnown: pinKnown,
    lineageRootId: lineageRootId,
    archived: archived,
    isLocalDraft: isLocalDraft,
    unread: unread,
    lastReadAt: lastReadAt,
  );

  /// Replaces only the server pin flag with a confirmed value, retaining
  /// rich list metadata.
  Session withPinned(bool pinned) => Session(
    id: id,
    title: title,
    model: model,
    source: source,
    messageCount: messageCount,
    totalTokens: totalTokens,
    costUsd: costUsd,
    hasKnownMessageCount: hasKnownMessageCount,
    hasContentPreview: hasContentPreview,
    isActive: isActive,
    preview: preview,
    startedAt: startedAt,
    endedAt: endedAt,
    lastActive: lastActive,
    pinned: pinned,
    lineageRootId: lineageRootId,
    archived: archived,
    isLocalDraft: isLocalDraft,
    unread: unread,
    lastReadAt: lastReadAt,
  );

  /// Replaces only the shared read state, retaining rich list metadata.
  Session withReadState({required bool unread, double? lastReadAt}) => Session(
    id: id,
    title: title,
    model: model,
    source: source,
    messageCount: messageCount,
    totalTokens: totalTokens,
    costUsd: costUsd,
    hasKnownMessageCount: hasKnownMessageCount,
    hasContentPreview: hasContentPreview,
    isActive: isActive,
    preview: preview,
    startedAt: startedAt,
    endedAt: endedAt,
    lastActive: lastActive,
    pinned: pinned,
    pinKnown: pinKnown,
    lineageRootId: lineageRootId,
    archived: archived,
    isLocalDraft: isLocalDraft,
    unread: unread,
    lastReadAt: lastReadAt,
  );

  /// Rebinds presentation metadata to a server-confirmed stored identity.
  /// A canonical conversation is no longer an unsaved local draft.
  Session withStoredId(String storedId) => Session(
    id: storedId,
    title: title,
    model: model,
    source: source,
    messageCount: messageCount,
    totalTokens: totalTokens,
    costUsd: costUsd,
    hasKnownMessageCount: hasKnownMessageCount,
    hasContentPreview: hasContentPreview,
    isActive: isActive,
    preview: preview,
    startedAt: startedAt,
    endedAt: endedAt,
    lastActive: lastActive,
    pinned: pinned,
    pinKnown: pinKnown,
    lineageRootId: lineageRootId ?? (storedId == id ? null : id),
    archived: archived,
    isLocalDraft: false,
    unread: unread,
    lastReadAt: lastReadAt,
  );

  /// Parses one session row.
  ///
  /// Set [ignoreIsActive] when the payload's `is_active` is a fixed
  /// placeholder rather than a liveness signal — the Projects RPC hardcodes
  /// `is_active: false` on every row (`_project_tree_row` in the gateway's
  /// `methods_projects`), so project rows must fall back to the recency
  /// window instead of rendering every fresh chat as Done.
  factory Session.fromJson(
    Map<String, dynamic> json, {
    bool ignoreIsActive = false,
  }) {
    // Type-tolerant readers: one row with a string-typed number must not
    // take down the whole session list with a TypeError mid-map.
    double? rustNumber(int mode, Object? value) {
      // Dart parses strings itself; only numbers/flags cross to Rust.
      // An asInt magnitude beyond 2^53 cannot round-trip through a
      // double exactly, so decline to the Dart original for it.
      const limit = 9007199254740992;
      double? parsed;
      if (value is String) {
        if (mode == 1) {
          final asIntValue = int.tryParse(value);
          if (asIntValue != null && asIntValue.abs() > limit) {
            throw const _SessionDecline();
          }
          parsed = asIntValue?.toDouble();
        } else {
          parsed = double.tryParse(value);
        }
      } else if (mode == 1 && value is int && value.abs() > limit) {
        throw const _SessionDecline();
      }
      final plan = _sessionPlan(
        () => rust_is.sessionNumberPlan(
          mode: mode,
          kind: value is num ? 1 : (value is String ? 2 : 0),
          num: value is num ? value.toDouble() : 0,
          parsedValue: parsed ?? 0,
          hasParsed: parsed != null,
        ),
      );
      // Exact twin expectation per mode.
      final double? want = switch (mode) {
        0 =>
          value is num
              ? value.toDouble()
              : value is String
              ? double.tryParse(value) ?? 0
              : 0,
        1 =>
          value is num
              ? (value.isFinite ? value.truncateToDouble() : null)
              : value is String
              ? int.tryParse(value)?.toDouble() ?? 0
              : 0,
        _ => () {
          final number = value is num
              ? value.toDouble()
              : double.tryParse('$value');
          return number != null && number.isFinite && number >= 0
              ? number
              : null;
        }(),
      };
      if (plan.length == 1 && plan.first == -1) {
        // Decline only for inexact asInt (non-finite / beyond 2^53).
        final inexact =
            mode == 1 &&
            ((value is num && (!value.isFinite || value.abs() > limit)) ||
                (parsed != null && (!parsed.isFinite || parsed.abs() > limit)));
        if (!inexact) {
          throw SessionPlanError('number decline w/o trigger');
        }
        throw const _SessionDecline();
      }
      if (plan.length == 1 && plan.first == 0) {
        if (mode != 2 || want != null) {
          throw SessionPlanError('number plan mismatch');
        }
        return null;
      }
      final exact =
          plan.length == 2 &&
          plan.first == 1 &&
          want != null &&
          ((plan[1].isNaN && want.isNaN) ||
              (plan[1] == want && plan[1].isNegative == want.isNegative));
      if (!exact) throw SessionPlanError('number plan mismatch');
      return want;
    }

    double asDouble(Object? value, [double fallback = 0]) {
      // Tier 13 (integrate27): non-finite numbers (or strings
      // parsing to them) fall back instead of poisoning
      // started/last-active/ended with infinity/NaN.
      if (value is num && !value.isFinite) return fallback;
      if (value is String) {
        final parsed = double.tryParse(value);
        if (parsed != null && !parsed.isFinite) return fallback;
      }
      if (fallback != 0) {
        // Rust plan has no fallback slot; plain Dart is primary here.
        if (value is num) return value.toDouble();
        if (value is String) return double.tryParse(value) ?? fallback;
        return fallback;
      }
      return rustNumber(0, value)!;
    }

    int asInt(Object? value, [int fallback = 0]) {
      try {
        if (fallback == 0) return rustNumber(1, value)!.toInt();
      } on _SessionDecline {
        // Inexact asInt: Dart original decides exactly.
      }
      if (value is num && value.isFinite) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    double? amount(Object? value) => rustNumber(2, value);

    final input = amount(json['input_tokens']),
        output = amount(json['output_tokens']);
    final summed =
        amount(json['total_tokens']) ??
        (input != null && output != null ? input + output : null);
    final total = summed != null && summed.isFinite ? summed : null;
    final endedAt = json['ended_at'];
    final startedAt = asDouble(json['started_at']);
    final lastActive = asDouble(json['last_active'], startedAt);
    // The Gateway reports session liveness via `is_active`. `ended_at` is
    // only set for explicitly ended sessions, so it is NOT a liveness
    // signal on its own — using it alone marks every finished-but-not-ended
    // session as running. When `is_active` is absent (the current Gateway
    // API does not send it), mirror the Hermes dashboard's definition of an
    // active session: not ended, and touched within
    // [kSessionActiveWindowSeconds]. Payloads whose `is_active` is a fixed
    // placeholder (Projects RPC rows) pass [ignoreIsActive] and always take
    // the recency path.
    final isActiveJson = json['is_active'];
    // Tier 13 cast fallback: non-string identity/display
    // fields take the absent default instead of throwing a
    // TypeError that takes down the whole session list.
    String str(Object? value, String fallback) =>
        value is String ? value : fallback;
    return Session(
      id: str(json['id'], ''),
      title: str(json['title'], 'Untitled'),
      model: str(json['model'], 'Default'),
      source: str(json['source'], ''),
      messageCount: asInt(json['message_count']),
      totalTokens: total?.toInt(),
      costUsd: amount(
        json['actual_cost_usd'] ??
            json['estimated_cost_usd'] ??
            json['cost_usd'],
      ),
      hasKnownMessageCount:
          json['message_count'] is int && (json['message_count'] as int) >= 0,
      isActive: _sessionActive(
        ignoreIsActive,
        isActiveJson,
        endedAt,
        lastActive,
      ),
      preview: AndroidPromptContext.sessionPreview(str(json['preview'], '')),
      hasContentPreview: str(json['preview'], '').trim().isNotEmpty,
      startedAt: startedAt,
      endedAt: endedAt == null ? null : asDouble(endedAt),
      lastActive: lastActive,
      pinned: json['pinned'] == true,
      pinKnown: json['pinned'] is bool,
      lineageRootId: json['_lineage_root_id'] is String
          ? json['_lineage_root_id'] as String
          : null,
      archived: json['archived'] == true,
      isLocalDraft: false,
      unread: json['unread'] == true || json['unread'] == 1,
      lastReadAt:
          json['last_read_at'] is num && (json['last_read_at'] as num).isFinite
          ? (json['last_read_at'] as num).toDouble()
          : null,
    );
  }
}

bool _sessionActive(
  bool ignoreIsActive,
  Object? isActiveJson,
  Object? endedAt,
  double lastActive,
) {
  final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
  final want = !ignoreIsActive && isActiveJson is bool
      ? isActiveJson
      : (endedAt == null && (now - lastActive) < kSessionActiveWindowSeconds);
  final code = _sessionPlan(
    () => rust_is.sessionActiveCode(
      ignoreIsActive: ignoreIsActive,
      isActiveIsBool: isActiveJson is bool,
      isActive: isActiveJson is bool && isActiveJson,
      endedIsNull: endedAt == null,
      nowSeconds: now,
      lastActive: lastActive,
    ),
  );
  if (code != (want ? 1 : 0)) {
    throw SessionPlanError('active code mismatch');
  }
  return want;
}
