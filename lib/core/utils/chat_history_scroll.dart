import '../../src/rust/api/chat_scroll.dart' as rust_scroll;
import '../../src/rust/frb_generated.dart' show RustLib;
import 'android_prompt_context.dart';

bool _rustScrollInitStarted = false;

void _noteRustScrollFailure() {
  if (!_rustScrollInitStarted) {
    _rustScrollInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Pure history and scroll rules shared by [ChatScreen] and its tests.
List<Map<String, dynamic>> buildRestChatHistory(
  Iterable<Map<String, dynamic>> messages,
) {
  final rows = messages.toList();
  try {
    final plan = rust_scroll.chatRestHistoryPlan(
      hasRole: [for (final message in rows) message['role'] != null],
      roleIsUser: [for (final message in rows) message['role'] == 'user'],
      hasWireContent: [
        for (final message in rows)
          message.containsKey(AndroidPromptContext.wireContentKey),
      ],
      hasContent: [for (final message in rows) message['content'] != null],
    );
    if (plan.length == rows.length * 2) {
      return [
        for (var i = 0; i < rows.length; i++)
          {
            'role': plan[i * 2] == 1 ? 'user' : rows[i]['role'],
            'content': switch (plan[i * 2 + 1]) {
              0 => rows[i][AndroidPromptContext.wireContentKey],
              1 => rows[i]['content'],
              _ => '',
            },
          },
      ];
    }
  } catch (_) {
    _noteRustScrollFailure();
  }
  return [
    for (final message in rows)
      {
        'role': message['role'] ?? 'user',
        // A local SSE bubble holds plain text while the history reload is
        // pending. Reuse the actual prior request, not its display projection.
        'content':
            message['role'] == 'user' &&
                message.containsKey(AndroidPromptContext.wireContentKey)
            ? message[AndroidPromptContext.wireContentKey]
            : message['content'] ?? '',
      },
  ];
}

/// A request to align the chat with its current end.
class ChatScrollTarget {
  const ChatScrollTarget.end();
}

/// Owns one-shot opening alignment and sticky streaming auto-follow.
///
/// Opening a chat deliberately has no saved-offset path. The screen may run
/// the returned end alignment over several bounded layout frames, but refresh
/// and completion cannot arm it again.
class ChatScrollCoordinator {
  final double nearEndThreshold;
  bool _initialEndAlignmentConsumed = false;
  bool _streaming = false;
  bool _followStreaming = false;

  ChatScrollCoordinator({this.nearEndThreshold = 200});

  bool get initialEndAlignmentConsumed => _initialEndAlignmentConsumed;
  bool get shouldFollowStreaming => _streaming && _followStreaming;

  bool isNearEnd({required double pixels, required double maxScrollExtent}) {
    try {
      return rust_scroll.chatScrollIsNearEnd(
            pixels: pixels,
            maxScrollExtent: maxScrollExtent,
            threshold: nearEndThreshold,
          ) ==
          1;
    } catch (_) {
      _noteRustScrollFailure();
    }
    return pixels >= maxScrollExtent - nearEndThreshold;
  }

  bool? _applyPlan(int event, {bool isNearEnd = false}) {
    try {
      final plan = rust_scroll.chatScrollCoordinatorPlan(
        consumed: _initialEndAlignmentConsumed,
        streaming: _streaming,
        follow: _followStreaming,
        event: event,
        isNearEnd: isNearEnd,
      );
      if (plan.length == 5) {
        _initialEndAlignmentConsumed = plan[0] == 1;
        _streaming = plan[1] == 1;
        _followStreaming = plan[2] == 1;
        return plan[3] == 1;
      }
    } catch (_) {
      _noteRustScrollFailure();
    }
    return null;
  }

  /// Arms normal opening-at-end exactly once for this screen instance.
  ChatScrollTarget? consumeInitialEndAlignment() {
    final planned = _applyPlan(0);
    if (planned != null) {
      return planned ? const ChatScrollTarget.end() : null;
    }
    if (_initialEndAlignmentConsumed) return null;
    _initialEndAlignmentConsumed = true;
    return const ChatScrollTarget.end();
  }

  void beginStreaming({required bool isNearEnd}) {
    if (_applyPlan(1, isNearEnd: isNearEnd) != null) return;
    if (_streaming) return;
    _streaming = true;
    _followStreaming = isNearEnd;
  }

  /// Only direct user scrolling changes the sticky streaming-follow choice.
  void updateFromUserScroll({required bool isNearEnd}) {
    if (_applyPlan(2, isNearEnd: isNearEnd) != null) return;
    if (!_streaming) return;
    _followStreaming = isNearEnd;
  }

  ChatScrollTarget? streamingContentChanged() {
    final planned = _applyPlan(3);
    if (planned != null) {
      return planned ? const ChatScrollTarget.end() : null;
    }
    return shouldFollowStreaming ? const ChatScrollTarget.end() : null;
  }

  /// Completes streaming without consulting any historical position.
  ChatScrollTarget? endStreaming() {
    final planned = _applyPlan(4);
    if (planned != null) {
      return planned ? const ChatScrollTarget.end() : null;
    }
    final target = shouldFollowStreaming ? const ChatScrollTarget.end() : null;
    _streaming = false;
    _followStreaming = false;
    return target;
  }

  void cancelStreaming() {
    if (_applyPlan(5) != null) return;
    _streaming = false;
    _followStreaming = false;
  }
}

/// State for the floating end affordance and its new-message indicator.
///
/// The affordance has a generous visibility threshold, while unread state is
/// cleared only at the actual end (within [endTolerance]). Merely requesting a
/// jump never clears the indicator; the subsequent position update does.
class ChatEndAffordanceController {
  final double showThreshold;
  final double endTolerance;
  bool _isAtEnd = true;
  bool _isVisible = false;
  int _newMessageCount = 0;

  ChatEndAffordanceController({
    this.showThreshold = 200,
    this.endTolerance = 1,
  });

  bool get isAtEnd => _isAtEnd;
  bool get isVisible => _isVisible;
  int get newMessageCount => _newMessageCount;

  /// Returns whether observable affordance state changed.
  bool updatePosition({
    required double pixels,
    required double maxScrollExtent,
    bool clearUnreadAtEnd = true,
  }) {
    try {
      final plan = rust_scroll.chatScrollAffordancePlan(
        isAtEnd: _isAtEnd,
        isVisible: _isVisible,
        count: _newMessageCount,
        pixels: pixels,
        maxScrollExtent: maxScrollExtent,
        showThreshold: showThreshold,
        endTolerance: endTolerance,
        clearUnreadAtEnd: clearUnreadAtEnd,
      );
      if (plan.length == 4) {
        _isAtEnd = plan[0] == 1;
        _isVisible = plan[1] == 1;
        _newMessageCount = plan[2];
        return plan[3] == 1;
      }
    } catch (_) {
      _noteRustScrollFailure();
    }
    final previousAtEnd = _isAtEnd;
    final previousVisible = _isVisible;
    final previousCount = _newMessageCount;
    final distance = (maxScrollExtent - pixels).clamp(0, double.infinity);

    _isAtEnd = distance <= endTolerance;
    _isVisible = distance > showThreshold;
    if (_isAtEnd && clearUnreadAtEnd) _newMessageCount = 0;

    return previousAtEnd != _isAtEnd ||
        previousVisible != _isVisible ||
        previousCount != _newMessageCount;
  }

  /// Registers one newly materialized message, never individual stream deltas.
  ///
  /// Content that is already being followed will reach the end immediately and
  /// therefore does not briefly create unread state.
  bool registerMaterializedMessage({required bool willFollow}) {
    try {
      final plan = rust_scroll.chatScrollRegisterPlan(
        count: _newMessageCount,
        willFollow: willFollow,
      );
      if (plan.length == 2) {
        _newMessageCount = plan[0];
        return plan[1] == 1;
      }
    } catch (_) {
      _noteRustScrollFailure();
    }
    if (willFollow) return false;
    _newMessageCount += 1;
    return true;
  }
}
