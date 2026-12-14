/// Sandboxed renderer contract shared by Classic and NextGen.
///
/// A widget may ask the owning chat to continue, but only through a
/// token-matched intent that the user gestured and that names this widget's
/// opaque origin. Chat text is never evaluated as a program.
library;

import '../../src/rust/api/render_provider.dart' as rust_render;

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud;
/// Dart keeps only documented declines.
final class RenderContractPlanError extends StateError {
  RenderContractPlanError(super.message);
}

bool _renderUnpairedSurrogate(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= s.length ||
          s.codeUnitAt(i + 1) < 0xdc00 ||
          s.codeUnitAt(i + 1) > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

const intentMessageType = 'hermes-inline-preview-intent';

/// Over-long intents are rejected whole. They are never sliced.
const maxIntentLength = 500;

/// One accepted intent per widget per second. Acceptance is stamped before
/// delivery starts, and nothing is accepted while a delivery is in flight.
const intentThrottleMs = 1000;

const minFrameHeight = 120;
const maxFrameHeight = 1200;

String opaqueWidgetOrigin(String widgetId) {
  final want = 'opaque://widget/$widgetId';
  if (_renderUnpairedSurrogate(widgetId)) return want;
  final String origin;
  try {
    origin = rust_render.widgetOrigin(widgetId: widgetId);
  } catch (_) {
    throw RenderContractPlanError('widget origin plan failed');
  }
  if (origin != want) {
    throw RenderContractPlanError('widget origin plan mismatch');
  }
  return want;
}

sealed class IntentDecision {
  const IntentDecision();
}

class IntentAccepted extends IntentDecision {
  const IntentAccepted(this.prompt, {this.id});

  final String prompt;
  final int? id;
}

class IntentRejected extends IntentDecision {
  const IntentRejected(
    this.error, {
    this.id,
    this.maxLength,
    this.retryAfterMs,
  });

  /// `invalid`, `too_long`, `throttled`, `undelivered`, or `no_gesture`.
  final String error;
  final int? id;
  final int? maxLength;
  final int? retryAfterMs;
}

int? _intentIdDart(Object? value) =>
    value is int && value.bitLength < 53 ? value : null;

int? _intentId(Object? value) {
  final want = _intentIdDart(value);
  final int code;
  try {
    code = rust_render.intentIdCode(
      isInt: value is int,
      bitLength: value is int ? value.bitLength : 0,
    );
  } catch (_) {
    throw RenderContractPlanError('intent id plan failed');
  }
  if (code != (want != null ? 1 : 0)) {
    throw RenderContractPlanError('intent id plan mismatch: $code');
  }
  return want;
}

IntentDecision? evaluateWidgetIntent({
  required Object? data,
  required String token,
  required int nowMs,
  required int lastAcceptedAtMs,
  required bool userGesture,
  required String origin,
  required String expectedOrigin,
  bool inFlight = false,
}) {
  final want = _evaluateWidgetIntentOriginal(
    data: data,
    token: token,
    nowMs: nowMs,
    lastAcceptedAtMs: lastAcceptedAtMs,
    userGesture: userGesture,
    origin: origin,
    expectedOrigin: expectedOrigin,
    inFlight: inFlight,
  );
  final isMap = data is Map;
  final raw = isMap ? data['prompt'] : null;
  // Declines: non-ASCII prompt (Dart Unicode trim) and timestamps too
  // large for exact f64 elapsed math.
  if (raw is String && raw.codeUnits.any((c) => c > 0x7f)) return want;
  const exactLimit = 9007199254740992; // 2^53
  // i64-min abs() wraps negative in Dart; decline it explicitly first.
  const i64Min = -9223372036854775808;
  if (nowMs == i64Min || lastAcceptedAtMs == i64Min) return want;
  if (nowMs.abs() > exactLimit || lastAcceptedAtMs.abs() > exactLimit) {
    return want;
  }
  // Retry-after (1000 - elapsed) must fit the i32 plan slot exactly:
  // elapsed < 1000 - 2147483647 saturates the Rust cast.
  final elapsed = nowMs - lastAcceptedAtMs;
  if (lastAcceptedAtMs > 0 && (elapsed < -2147482647 || elapsed > 2147483647)) {
    return want;
  }
  var prompt = '';
  var promptLen = -1;
  if (raw is String) {
    final List<String> trimmed;
    try {
      trimmed = rust_render.intentTrimmedPrompt(prompt: raw);
    } catch (_) {
      throw RenderContractPlanError('intent prompt plan failed');
    }
    final wantPrompt = raw.trim();
    if (wantPrompt.isEmpty) {
      if (trimmed.isNotEmpty) {
        throw RenderContractPlanError('intent prompt plan mismatch');
      }
    } else {
      if (trimmed.length != 1 || trimmed.first != wantPrompt) {
        throw RenderContractPlanError('intent prompt plan mismatch');
      }
      prompt = trimmed.first;
      promptLen = prompt.length;
    }
  }
  final List<int> plan;
  try {
    plan = rust_render.intentDecisionPlan(
      isMap: isMap,
      typeOk: isMap && data['type'] == intentMessageType,
      tokenOk: isMap && data['token'] == token,
      originOk: origin == expectedOrigin,
      userGesture: userGesture,
      promptLen: promptLen,
      inFlight: inFlight,
      nowMs: nowMs.toDouble(),
      lastAcceptedAtMs: lastAcceptedAtMs.toDouble(),
    );
  } catch (_) {
    throw RenderContractPlanError('intent decision plan failed');
  }
  final id = isMap ? _intentId(data['id']) : null;
  if (plan.length != 3) {
    throw RenderContractPlanError('intent decision plan malformed');
  }
  final got = switch (plan[0]) {
    0 => null,
    1 => IntentAccepted(prompt, id: id),
    2 => IntentRejected('no_gesture', id: id),
    3 => IntentRejected('invalid', id: id),
    4 => IntentRejected('too_long', id: id, maxLength: plan[2]),
    5 => IntentRejected('throttled', id: id, retryAfterMs: plan[1]),
    _ => throw RenderContractPlanError(
      'intent decision plan mismatch: ${plan[0]}',
    ),
  };
  final same = switch ((want, got)) {
    (null, null) => true,
    (IntentAccepted a, IntentAccepted b) =>
      a.prompt == b.prompt && a.id == b.id,
    (IntentRejected a, IntentRejected b) =>
      a.error == b.error &&
          a.id == b.id &&
          a.maxLength == b.maxLength &&
          a.retryAfterMs == b.retryAfterMs,
    _ => false,
  };
  if (!same) {
    throw RenderContractPlanError('intent decision plan mismatch');
  }
  return want;
}

/// Pure gate for a widget post. A wrong token or a foreign origin is ignored
/// (`null`) so the caller does not acknowledge a frame it does not own.
/// A matching frame always gets an explicit accept or reject.
IntentDecision? _evaluateWidgetIntentOriginal({
  required Object? data,
  required String token,
  required int nowMs,
  required int lastAcceptedAtMs,
  required bool userGesture,
  required String origin,
  required String expectedOrigin,
  bool inFlight = false,
}) {
  if (data is! Map) return null;
  if (data['type'] != intentMessageType || data['token'] != token) {
    return null;
  }
  if (origin != expectedOrigin) return null;
  final id = _intentIdDart(data['id']);
  if (!userGesture) {
    return IntentRejected('no_gesture', id: id);
  }
  final raw = data['prompt'];
  final prompt = raw is String ? raw.trim() : '';
  if (prompt.isEmpty) {
    return IntentRejected('invalid', id: id);
  }
  if (prompt.length > maxIntentLength) {
    return IntentRejected('too_long', id: id, maxLength: maxIntentLength);
  }
  if (inFlight) {
    return IntentRejected('throttled', id: id, retryAfterMs: intentThrottleMs);
  }
  if (lastAcceptedAtMs > 0) {
    final elapsed = nowMs - lastAcceptedAtMs;
    if (elapsed < intentThrottleMs) {
      return IntentRejected(
        'throttled',
        id: id,
        retryAfterMs: intentThrottleMs - elapsed,
      );
    }
  }
  return IntentAccepted(prompt, id: id);
}

/// Starting height from a directive attribute. Measurement may replace it.
int? directiveFrameHeight(String? raw) {
  final want = _directiveFrameHeightOriginal(raw);
  // Non-ASCII decline: Dart int.tryParse Unicode whitespace stays exact.
  if (raw != null && raw.codeUnits.any((c) => c > 0x7f)) return want;
  // i64-min magnitude decline: Dart tryParse accepts -9223372036854775808
  // (and hex form), Rust magnitude parse cannot.
  // Any spelling (leading zeros, hex) that parses to i64-min declines.
  if (raw != null && int.tryParse(raw) == -9223372036854775808) {
    return want;
  }
  final List<int> plan;
  try {
    plan = rust_render.directiveFrameHeightPlan(raw: raw);
  } catch (_) {
    throw RenderContractPlanError('directive height plan failed');
  }
  if (want == null ? plan.isNotEmpty : plan.length != 1 || plan.first != want) {
    throw RenderContractPlanError('directive height plan mismatch');
  }
  return want;
}

int? _directiveFrameHeightOriginal(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parsed = int.tryParse(raw);
  if (parsed == null) return null;
  return parsed.clamp(minFrameHeight, maxFrameHeight);
}
