import '../../src/rust/api/chat_time.dart' as rust_chat_time;

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class ChatMessageTimePlanError extends StateError {
  ChatMessageTimePlanError(super.message);
}

bool _cmtLoneSurrogate(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xDC00 ||
          units[i + 1] > 0xDFFF) {
        return true;
      }
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

T _cmtPlan<T>(T Function() call) {
  try {
    return call();
  } on ChatMessageTimePlanError {
    rethrow;
  } catch (_) {
    throw ChatMessageTimePlanError('chat time plan failed');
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
    if (value is! num) return null;
    final want = _dartRecordedTime(value);
    final ms = _cmtPlan(
      () => rust_chat_time.chatRecordedMsPlan(seconds: value.toDouble()),
    );
    if (want == null) {
      if (ms != -1) {
        throw ChatMessageTimePlanError('recorded ms decline mismatch');
      }
      return null;
    }
    if (!ms.isFinite || ms != want.millisecondsSinceEpoch.toDouble()) {
      throw ChatMessageTimePlanError('recorded ms plan mismatch');
    }
    return want;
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
    if (tag is! String) return null;
    final want = switch (tag) {
      'sent' => ChatMessageTimeSource.sent,
      'received' => ChatMessageTimeSource.received,
      _ => null,
    };
    if (_cmtLoneSurrogate(tag)) return want;
    final code = _cmtPlan(() => rust_chat_time.chatTimeSourceCode(source: tag));
    if (code == -1) {
      // Decline is only legitimate for non-ASCII tags.
      if (tag.codeUnits.every((unit) => unit < 128)) {
        throw ChatMessageTimePlanError('source decline without trigger');
      }
      return want;
    }
    final wantCode = switch (want) {
      ChatMessageTimeSource.sent => 1,
      ChatMessageTimeSource.received => 2,
      _ => 0,
    };
    if (code != wantCode) {
      throw ChatMessageTimePlanError('source code mismatch');
    }
    return want;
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
    // Validate everything (PlanError included) before mutating the row.
    final adoptServer =
        recordedTime(row['timestamp']) == null &&
        recordedTime(serverTimestamp) != null;
    final probe = adoptServer
        ? (Map<String, dynamic>.from(row)..['timestamp'] = serverTimestamp)
        : row;
    if (fromRow(probe) != null) {
      if (adoptServer) row['timestamp'] = serverTimestamp;
      return;
    }
    if (adoptServer) row['timestamp'] = serverTimestamp;
    row[observedAtKey] = (at ?? DateTime.now()).millisecondsSinceEpoch;
    row[sourceKey] = source.name;
  }
}
