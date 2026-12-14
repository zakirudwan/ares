import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/reading_controls.dart' as rust_reading;

/// Rust reading-controls plan failed or was malformed.
final class ReadingControlsPlanError extends StateError {
  ReadingControlsPlanError(super.message);
}

T _readingPlan<T>(T Function() call) {
  try {
    return call();
  } on ReadingControlsPlanError {
    rethrow;
  } catch (e) {
    throw ReadingControlsPlanError('reading plan native failure: $e');
  }
}

String _ffiSafeKey(String value) {
  final units = value.codeUnits;
  final out = <int>[];
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xd800 &&
        u <= 0xdbff &&
        i + 1 < units.length &&
        units[i + 1] >= 0xdc00 &&
        units[i + 1] <= 0xdfff) {
      out.add(u);
      out.add(units[++i]);
    } else if (u >= 0xd800 && u <= 0xdfff) {
      out.add(0x21);
    } else {
      out.add(u);
    }
  }
  return String.fromCharCodes(out);
}

/// Faces shipped with Ares. The chooser does not enumerate fonts installed
/// elsewhere on the computer: Flutter has no portable catalogue of those.
enum AresTypeface {
  platform,
  geist,
  geistMono,
  cinzel;

  String? get family => switch (this) {
    AresTypeface.platform => null,
    AresTypeface.geist => 'Geist',
    AresTypeface.geistMono => 'GeistMono',
    AresTypeface.cinzel => 'Cinzel',
  };

  static const chatChoices = <AresTypeface>[
    AresTypeface.platform,
    AresTypeface.geist,
    AresTypeface.cinzel,
  ];

  static const terminalChoices = <AresTypeface>[
    AresTypeface.platform,
    AresTypeface.geistMono,
  ];

  static AresTypeface? named(Object? value) => values.asNameMap()[value];
}

/// Forces the transcript only. Automatic follows the locale's direction.
enum TranscriptDirection {
  automatic,
  leftToRight,
  rightToLeft;

  TextDirection? get textDirection => switch (this) {
    TranscriptDirection.automatic => null,
    TranscriptDirection.leftToRight => TextDirection.ltr,
    TranscriptDirection.rightToLeft => TextDirection.rtl,
  };

  static TranscriptDirection? named(Object? value) => values.asNameMap()[value];
}

/// Inline embeds, as in Hermes Desktop: Ask shows a placeholder until the
/// reader allows each embed or service; Always loads them; Off keeps plain
/// links. Nothing is fetched for an embed the mode does not permit.
enum InlineEmbedMode {
  ask,
  always,
  off;

  static InlineEmbedMode? named(Object? value) => values.asNameMap()[value];
}

/// Device-local reading preferences. One JSON value, written in order.
class ReadingControls extends ChangeNotifier {
  ReadingControls(this._preferences)
    : _state = _ReadingState.decode(_preferences.get(preferenceKey));

  static const preferenceKey = 'presentation.reading.v1';

  /// Lowest user-bubble fill that still keeps the accent recognisable.
  static const minBubbleOpacity = 0.7;

  /// Services with a standing "Always allow"; the oldest drops first.
  static const maxAllowedEmbeds = 64;

  /// A provider id (`youtube`) or `image:` and an image host.
  static bool _isEmbedServiceKeyDart(String service) =>
      _providerKey.hasMatch(service) ||
      (service.startsWith('image:') && _hostKey.hasMatch(service.substring(6)));

  static bool isEmbedServiceKey(String service) {
    final code = _readingPlan(
      () => rust_reading.embedServiceKeyCode(service: _ffiSafeKey(service)),
    );
    final want = _isEmbedServiceKeyDart(service) ? 1 : 0;
    if (code != want) {
      throw ReadingControlsPlanError('embed service key plan malformed');
    }
    return code == 1;
  }

  static final _providerKey = RegExp(r'^[a-z]{1,32}$');
  static final _hostKey = RegExp(r'^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?$');

  final SharedPreferences _preferences;
  _ReadingState _state;
  Future<void> _tail = Future<void>.value();
  var _disposed = false;

  AresTypeface get chatFont => _state.chatFont;
  AresTypeface get terminalFont => _state.terminalFont;
  TranscriptDirection get direction => _state.direction;
  double get bubbleOpacity => _state.bubbleOpacity;
  InlineEmbedMode get embedMode => _state.embedMode;

  /// Services the reader always allows, in the order they were allowed.
  Set<String> get allowedEmbeds => _state.allowedEmbeds;
  bool get emojiReactions => _state.emojiReactions;
  bool get celebrationHearts => _state.celebrationHearts;

  static ReadingControls? maybeOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ReadingScope>();
    return scope?.controls;
  }

  Future<void> setChatFont(AresTypeface value) =>
      _change((state) => state.copy(chatFont: value));

  Future<void> setTerminalFont(AresTypeface value) =>
      _change((state) => state.copy(terminalFont: value));

  Future<void> setDirection(TranscriptDirection value) =>
      _change((state) => state.copy(direction: value));

  Future<void> setBubbleOpacity(double value) {
    if (!value.isFinite) return Future<void>.value();
    final opacity = _readingPlan(
      () => rust_reading.bubbleOpacityPlan(value: value),
    );
    if (opacity != value.clamp(minBubbleOpacity, 1.0).toDouble()) {
      throw ReadingControlsPlanError('bubble opacity plan malformed');
    }
    return _change((state) => state.copy(bubbleOpacity: opacity));
  }

  Future<void> setEmbedMode(InlineEmbedMode value) =>
      _change((state) => state.copy(embedMode: value));

  /// "Always allow" for one service. Invalid keys are ignored.
  Future<void> allowEmbedService(String service) {
    if (!isEmbedServiceKey(service)) return Future<void>.value();
    return _change((state) {
      final plan = _readingPlan(
        () => rust_reading.allowEmbedPlan(
          present: state.allowedEmbeds.contains(service),
          currentLen: state.allowedEmbeds.length,
        ),
      );
      final want = state.allowedEmbeds.contains(service)
          ? 0
          : (state.allowedEmbeds.length >= maxAllowedEmbeds ? 2 : 1);
      if (plan != want) {
        throw ReadingControlsPlanError('allow embed plan malformed');
      }
      if (plan == 0) return state;
      final next = [...state.allowedEmbeds, service];
      return state.copy(
        allowedEmbeds: next
            .skip(math.max(0, next.length - maxAllowedEmbeds))
            .toSet(),
      );
    });
  }

  Future<void> resetAllowedEmbeds() =>
      _change((state) => state.copy(allowedEmbeds: const {}));

  Future<void> setEmojiReactions(bool value) =>
      _change((state) => state.copy(emojiReactions: value));

  Future<void> setCelebrationHearts(bool value) =>
      _change((state) => state.copy(celebrationHearts: value));

  Future<void> _change(_ReadingState Function(_ReadingState state) change) {
    final result = _tail.then((_) async {
      final next = change(_state);
      final encoded = jsonEncode(next.encode());
      final previous = _preferences.get(preferenceKey);
      if (previous == encoded) {
        _state = next;
        return;
      }
      try {
        if (!await _preferences.setString(preferenceKey, encoded)) {
          throw StateError('Could not save reading settings.');
        }
      } catch (_) {
        try {
          if (previous is String) {
            await _preferences.setString(preferenceKey, previous);
          } else {
            await _preferences.remove(preferenceKey);
          }
        } catch (_) {}
        rethrow;
      }
      _state = next;
      if (!_disposed) notifyListeners();
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _ReadingScope extends InheritedNotifier<ReadingControls> {
  const _ReadingScope({required ReadingControls controls, required super.child})
    : super(notifier: controls);

  ReadingControls get controls => notifier!;
}

/// Publishes [ReadingControls] without owning their lifetime.
class ReadingScope extends StatelessWidget {
  const ReadingScope({super.key, required this.controls, required this.child});

  final ReadingControls controls;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _ReadingScope(controls: controls, child: child);
}

final class _ReadingState {
  const _ReadingState({
    this.chatFont = AresTypeface.platform,
    this.terminalFont = AresTypeface.geistMono,
    this.direction = TranscriptDirection.automatic,
    this.bubbleOpacity = 1,
    this.embedMode = InlineEmbedMode.ask,
    this.allowedEmbeds = const {},
    this.emojiReactions = false,
    this.celebrationHearts = false,
  });

  final AresTypeface chatFont;
  final AresTypeface terminalFont;
  final TranscriptDirection direction;
  final double bubbleOpacity;
  final InlineEmbedMode embedMode;
  final Set<String> allowedEmbeds;
  final bool emojiReactions;
  final bool celebrationHearts;

  _ReadingState copy({
    AresTypeface? chatFont,
    AresTypeface? terminalFont,
    TranscriptDirection? direction,
    double? bubbleOpacity,
    InlineEmbedMode? embedMode,
    Set<String>? allowedEmbeds,
    bool? emojiReactions,
    bool? celebrationHearts,
  }) => _ReadingState(
    chatFont: chatFont ?? this.chatFont,
    terminalFont: terminalFont ?? this.terminalFont,
    direction: direction ?? this.direction,
    bubbleOpacity: bubbleOpacity ?? this.bubbleOpacity,
    embedMode: embedMode ?? this.embedMode,
    allowedEmbeds: allowedEmbeds == null
        ? this.allowedEmbeds
        : Set.unmodifiable(allowedEmbeds),
    emojiReactions: emojiReactions ?? this.emojiReactions,
    celebrationHearts: celebrationHearts ?? this.celebrationHearts,
  );

  Map<String, Object> encode() => {
    'chatFont': chatFont.name,
    'terminalFont': terminalFont.name,
    'direction': direction.name,
    'bubbleOpacity': bubbleOpacity,
    'embedMode': embedMode.name,
    'allowedEmbeds': allowedEmbeds.toList(),
    'emojiReactions': emojiReactions,
    'celebrationHearts': celebrationHearts,
  };

  static _ReadingState decode(Object? raw) {
    const fallback = _ReadingState();
    if (raw is! String || raw.length > 32 * 1024) return fallback;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return fallback;
      final opacity = map['bubbleOpacity'];
      if (opacity is! num || !opacity.isFinite) return fallback;
      final chat = AresTypeface.named(map['chatFont']);
      final terminal = AresTypeface.named(map['terminalFont']);
      final direction = TranscriptDirection.named(map['direction']);
      if (chat == null ||
          terminal == null ||
          direction == null ||
          map['emojiReactions'] is! bool ||
          map['celebrationHearts'] is! bool) {
        return fallback;
      }
      if (!AresTypeface.chatChoices.contains(chat) ||
          !AresTypeface.terminalChoices.contains(terminal)) {
        return fallback;
      }
      return _ReadingState(
        chatFont: chat,
        terminalFont: terminal,
        direction: direction,
        bubbleOpacity: _opacity(opacity.toDouble()),
        // The old on/off switch: on loaded every https image (Always), off
        // kept them as links, which Ask now does until the reader chooses.
        embedMode: _embedMode(map),
        allowedEmbeds: Set.unmodifiable(_allowed(map['allowedEmbeds'])),
        emojiReactions: map['emojiReactions'] as bool,
        celebrationHearts: map['celebrationHearts'] as bool,
      );
    } on FormatException {
      return fallback;
    } on ReadingControlsPlanError {
      // Plain recovery: a malformed native plan must not crash startup;
      // stored JSON is untouched until the reader changes a setting.
      return fallback;
    }
  }

  static double _opacity(double value) {
    final plan = _readingPlan(
      () => rust_reading.bubbleOpacityPlan(value: value),
    );
    if (plan != value.clamp(ReadingControls.minBubbleOpacity, 1.0)) {
      throw ReadingControlsPlanError('bubble opacity plan malformed');
    }
    return plan;
  }

  static InlineEmbedMode _embedMode(Map<dynamic, dynamic> map) {
    final name = map['embedMode'];
    final index = _readingPlan(
      () => rust_reading.embedModeIndex(
        name: name is String ? _ffiSafeKey(name) : null,
        legacyExternal: map['externalEmbeds'] == true,
      ),
    );
    final want =
        (InlineEmbedMode.named(map['embedMode']) ??
                (map['externalEmbeds'] == true
                    ? InlineEmbedMode.always
                    : InlineEmbedMode.ask))
            .index;
    if (index != want) {
      throw ReadingControlsPlanError('embed mode plan malformed');
    }
    return InlineEmbedMode.values[index];
  }

  static Iterable<String> _allowed(Object? raw) {
    if (raw is! List) return const [];
    final plan = _readingPlan(
      () => rust_reading.allowedEmbedsPlan(
        services: [for (final e in raw) e is String ? _ffiSafeKey(e) : ''],
        isString: [for (final e in raw) e is String],
      ),
    );
    final validIndices = <int>[];
    final seen = <String>{};
    for (var i = 0; i < raw.length; i++) {
      final service = raw[i];
      if (service is String &&
          ReadingControls._isEmbedServiceKeyDart(service) &&
          seen.add(service)) {
        validIndices.add(i);
      }
    }
    final want = validIndices.skip(
      math.max(0, validIndices.length - ReadingControls.maxAllowedEmbeds),
    );
    if (plan.length != want.length ||
        !List.generate(
          plan.length,
          (i) => plan[i] == want.elementAt(i),
        ).every((e) => e)) {
      throw ReadingControlsPlanError('allowed embeds plan malformed');
    }
    return [for (final i in plan) raw[i] as String];
  }
}
