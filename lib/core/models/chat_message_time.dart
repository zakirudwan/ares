import '../../src/rust/api/chat_time.dart' as rust_chat_time;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustChatTimeInitStarted = false;

void _noteRustChatTimeFailure() {
  if (!_rustChatTimeInitStarted) {
    _rustChatTimeInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Message time is either recorded by the server or observed once at ingress.
/// Never call the observation helper while hydrating history or building UI.
enum ChatMessageTimeSource { recorded, sent, received }

class ChatMessageTime {
  final DateTime at;
  final ChatMessageTimeSource source;

  const ChatMessageTime(this.at, this.source);

  static const observedAtKey = '_chat_observed_at_ms';
  static const sourceKey = '_chat_time_source';

  /// The messages API specifies Unix seconds, including fractional seconds.
  /// Do not guess units, coerce strings, or accept invalid/overflowing dates.
  static DateTime? recordedTime(Object? value) {
    if (value is num) {
      try {
        final ms = rust_chat_time.chatRecordedMsPlan(
          seconds: value.toDouble(),
        );
        if (ms < 0) return null;
        return DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
      } catch (_) {
        _noteRustChatTimeFailure();
      }
    }
    return _dartRecordedTime(value);
  }

  static DateTime? _dartRecordedTime(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value <= 0 ||
        value > 253402300799) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      (value * 1000).round(),
      isUtc: true,
    );
  }

  static ChatMessageTime? fromRow(Map<String, dynamic> row) {
    final recorded = recordedTime(row['timestamp']);
    if (recorded != null) {
      return ChatMessageTime(recorded, ChatMessageTimeSource.recorded);
    }
    final ms = row[observedAtKey];
    final source = _sourceFromTag(row[sourceKey]);
    if (ms is! int || source == null) return null;
    final at = recordedTime(ms / 1000);
    return at == null ? null : ChatMessageTime(at, source);
  }

  static ChatMessageTimeSource? _sourceFromTag(Object? tag) {
    if (tag is String) {
      try {
        final code = rust_chat_time.chatTimeSourceCode(source: tag);
        if (code >= 0) {
          return switch (code) {
            1 => ChatMessageTimeSource.sent,
            2 => ChatMessageTimeSource.received,
            _ => null,
          };
        }
      } catch (_) {
        _noteRustChatTimeFailure();
      }
    }
    return switch (tag) {
      'sent' => ChatMessageTimeSource.sent,
      'received' => ChatMessageTimeSource.received,
      _ => null,
    };
  }

  /// Capture at the live send/body-receipt boundary, never on fetch/replay.
  /// Duplicate updates retain the first observation; a recorded time wins.
  static void observe(
    Map<String, dynamic> row, {
    required ChatMessageTimeSource source,
    DateTime? at,
    Object? serverTimestamp,
  }) {
    assert(source != ChatMessageTimeSource.recorded);
    if (recordedTime(row['timestamp']) == null &&
        recordedTime(serverTimestamp) != null) {
      row['timestamp'] = serverTimestamp;
    }
    if (fromRow(row) != null) return;
    row[observedAtKey] = (at ?? DateTime.now()).millisecondsSinceEpoch;
    row[sourceKey] = source.name;
  }
}
