import '../../src/rust/api/chat_scroll.dart' as rust_scroll;
import 'android_prompt_context.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// no Dart recomputation fallback remains in this file.
final class ChatScrollPlanError extends StateError {
  ChatScrollPlanError(super.message);
}

T _scrollPlan<T>(T Function() call) {
  try {
    return call();
  } on ChatScrollPlanError {
    rethrow;
  } catch (err) {
    throw ChatScrollPlanError('chat scroll plan failed: $err');
  }
}

bool _scrollBool(int code) {
  if (code != 0 && code != 1) {
    throw ChatScrollPlanError('chat scroll code invalid: $code');
  }
  return code == 1;
}

/// Pure history and scroll rules shared by [ChatScreen] and its tests.
List<Map<String, dynamic>> buildRestChatHistory(
  Iterable<Map<String, dynamic>> messages,
) {
  final rows = messages.toList();
  final plan = _scrollPlan(
    () => rust_scroll.chatRestHistoryPlan(
      hasRole: [for (final message in rows) message['role'] != null],
      roleIsUser: [for (final message in rows) message['role'] == 'user'],
      hasWireContent: [
        for (final message in rows)
          message.containsKey(AndroidPromptContext.wireContentKey),
      ],
      hasContent: [for (final message in rows) message['content'] != null],
    ),
  );
  if (plan.length != rows.length * 2) {
    throw ChatScrollPlanError(
      'chat scroll history plan malformed: ${plan.length} for ${rows.length}',
    );
  }
  for (var i = 0; i < rows.length; i++) {
    final expectedRole = rows[i]['role'] == null ? 1 : 0;
    final expectedContent =
        rows[i]['role'] == 'user' &&
            rows[i].containsKey(AndroidPromptContext.wireContentKey)
        ? 0
        : rows[i]['content'] != null
        ? 1
        : 2;
    if (plan[i * 2] != expectedRole || plan[i * 2 + 1] != expectedContent) {
      throw ChatScrollPlanError(
        'chat scroll history plan inconsistent at $i: $plan',
      );
    }
  }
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

  bool isNearEnd({required double pixels, required double maxScrollExtent}) =>
      _scrollBool(
        _scrollPlan(
          () => rust_scroll.chatScrollIsNearEnd(
            pixels: pixels,
            maxScrollExtent: maxScrollExtent,
            threshold: nearEndThreshold,
          ),
        ),
      );

  bool _applyPlan(int event, {bool isNearEnd = false}) {
    final plan = _scrollPlan(
      () => rust_scroll.chatScrollCoordinatorPlan(
        consumed: _initialEndAlignmentConsumed,
        streaming: _streaming,
        follow: _followStreaming,
        event: event,
        isNearEnd: isNearEnd,
      ),
    );
    if (plan.length != 5) {
      throw ChatScrollPlanError(
        'chat scroll coordinator plan malformed: $plan',
      );
    }
    // Validate every code and the transition before mutating any field.
    final next = [for (final code in plan) _scrollBool(code)];
    var consumed = _initialEndAlignmentConsumed;
    var streaming = _streaming;
    var follow = _followStreaming;
    var target = false;
    switch (event) {
      case 0:
        if (!consumed) {
          consumed = true;
          target = true;
        }
      case 1:
        if (!streaming) {
          streaming = true;
          follow = isNearEnd;
        }
      case 2:
        if (streaming) follow = isNearEnd;
      case 3:
        target = streaming && follow;
      case 4:
        target = streaming && follow;
        streaming = false;
        follow = false;
      case 5:
        streaming = false;
        follow = false;
      default:
        throw ChatScrollPlanError('chat scroll event invalid: $event');
    }
    if (next[0] != consumed ||
        next[1] != streaming ||
        next[2] != follow ||
        next[3] != target ||
        next[4] != (streaming && follow)) {
      throw ChatScrollPlanError(
        'chat scroll coordinator plan inconsistent: $plan',
      );
    }
    _initialEndAlignmentConsumed = next[0];
    _streaming = next[1];
    _followStreaming = next[2];
    return next[3];
  }

  /// Arms normal opening-at-end exactly once for this screen instance.
  ChatScrollTarget? consumeInitialEndAlignment() =>
      _applyPlan(0) ? const ChatScrollTarget.end() : null;

  void beginStreaming({required bool isNearEnd}) {
    _applyPlan(1, isNearEnd: isNearEnd);
  }

  /// Only direct user scrolling changes the sticky streaming-follow choice.
  void updateFromUserScroll({required bool isNearEnd}) {
    _applyPlan(2, isNearEnd: isNearEnd);
  }

  ChatScrollTarget? streamingContentChanged() =>
      _applyPlan(3) ? const ChatScrollTarget.end() : null;

  /// Completes streaming without consulting any historical position.
  ChatScrollTarget? endStreaming() =>
      _applyPlan(4) ? const ChatScrollTarget.end() : null;

  void cancelStreaming() {
    _applyPlan(5);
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
    if (_newMessageCount > 2147483647) {
      // i32 overflow would corrupt the plan; Dart decides plainly.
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
    final plan = _scrollPlan(
      () => rust_scroll.chatScrollAffordancePlan(
        isAtEnd: _isAtEnd,
        isVisible: _isVisible,
        count: _newMessageCount,
        pixels: pixels,
        maxScrollExtent: maxScrollExtent,
        showThreshold: showThreshold,
        endTolerance: endTolerance,
        clearUnreadAtEnd: clearUnreadAtEnd,
      ),
    );
    if (plan.length != 4 || plan[2] < 0) {
      throw ChatScrollPlanError('chat scroll affordance plan malformed: $plan');
    }
    final nextAtEnd = _scrollBool(plan[0]);
    final nextVisible = _scrollBool(plan[1]);
    final changed = _scrollBool(plan[3]);
    final distance = (maxScrollExtent - pixels).clamp(0, double.infinity);
    final expectedAtEnd = distance <= endTolerance;
    final expectedVisible = distance > showThreshold;
    final expectedCount = expectedAtEnd && clearUnreadAtEnd
        ? 0
        : _newMessageCount;
    final expectedChanged =
        _isAtEnd != expectedAtEnd ||
        _isVisible != expectedVisible ||
        _newMessageCount != expectedCount;
    if (nextAtEnd != expectedAtEnd ||
        nextVisible != expectedVisible ||
        plan[2] != expectedCount ||
        changed != expectedChanged) {
      throw ChatScrollPlanError(
        'chat scroll affordance plan inconsistent: $plan',
      );
    }
    _isAtEnd = nextAtEnd;
    _isVisible = nextVisible;
    _newMessageCount = plan[2];
    return changed;
  }

  /// Registers one newly materialized message, never individual stream deltas.
  ///
  /// Content that is already being followed will reach the end immediately and
  /// therefore does not briefly create unread state.
  bool registerMaterializedMessage({required bool willFollow}) {
    if (_newMessageCount >= 2147483647) {
      // Rust count+1 would overflow i32; Dart decides plainly.
      if (willFollow) return false;
      _newMessageCount += 1;
      return true;
    }
    final plan = _scrollPlan(
      () => rust_scroll.chatScrollRegisterPlan(
        count: _newMessageCount,
        willFollow: willFollow,
      ),
    );
    if (plan.length != 2 || plan[0] < 0) {
      throw ChatScrollPlanError('chat scroll register plan malformed: $plan');
    }
    final changed = _scrollBool(plan[1]);
    final expectedCount = willFollow ? _newMessageCount : _newMessageCount + 1;
    if (plan[0] != expectedCount || changed == willFollow) {
      throw ChatScrollPlanError(
        'chat scroll register plan inconsistent: $plan',
      );
    }
    _newMessageCount = plan[0];
    return changed;
  }
}
