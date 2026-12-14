/// Remembers, per logical tool-activity group, whether the user opened or
/// closed its card.
///
/// The card cannot keep this in its own `State`. The chat list is a
/// `ListView.builder`: while a turn streams, assistant text is inserted ahead
/// of the trailing tool card, so the card is rebuilt at a different index, and
/// rows that scroll out of the viewport are evicted altogether. Either way the
/// `State` — and with it the tap — is discarded, and the card falls back to its
/// default expansion in the middle of the run the user wanted closed.
///
/// Keyed by the group id from `ChatToolActivityGroup`, the choice follows the
/// group instead of the slot it occupies.
library;

import '../../src/rust/api/pins.dart' as rust_pins;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ToolActivityPinsPlanError extends StateError {
  ToolActivityPinsPlanError(super.message);
}

T _toolPinsPlan<T>(T Function() call) {
  try {
    return call();
  } on ToolActivityPinsPlanError {
    rethrow;
  } catch (err) {
    throw ToolActivityPinsPlanError('plan failed: $err');
  }
}

class ToolActivityGroupPins {
  static const maxPins = 100;
  final Map<String, bool> _pins = <String, bool>{};
  final Map<String, String> _aliases = <String, String>{};

  /// The choice this user made for [groupId], or `null` if they never touched
  /// that card.
  bool? operator [](String groupId) => _pins[groupId];

  void pin(String groupId, bool expanded) {
    final alias0 = _aliases[groupId];
    _validateTrim(
      _pins.length +
          (_pins.containsKey(groupId) ? 0 : 1) +
          (alias0 != null && !_pins.containsKey(alias0) ? 1 : 0),
      _aliases.length,
    );
    _pins.remove(groupId);
    _pins[groupId] = expanded;
    final alias = _aliases[groupId];
    if (alias != null) _put(alias, expanded);
    _trim();
  }

  /// Link an initially id-less activity to its later durable tool id. The
  /// alias is retained so a tap after the merge also follows history refresh.
  void alias(String groupId, String durableId) {
    if (groupId == durableId) return;
    final choice0 = _pins[groupId];
    _validateTrim(
      _pins.length + (choice0 != null && !_pins.containsKey(durableId) ? 1 : 0),
      _aliases.length + (_aliases.containsKey(groupId) ? 0 : 1),
    );
    _aliases.remove(groupId);
    _aliases[groupId] = durableId;
    final choice = _pins[groupId];
    if (choice != null && !_pins.containsKey(durableId)) {
      _put(durableId, choice);
    }
    _trim();
  }

  void _put(String id, bool expanded) {
    _pins.remove(id);
    _pins[id] = expanded;
  }

  void _validateTrim(int pinLen, int aliasLen) {
    final want = [
      pinLen > maxPins ? pinLen - maxPins : 0,
      aliasLen > maxPins ? aliasLen - maxPins : 0,
    ];
    final counts = _toolPinsPlan(
      () => rust_pins.pinsTrimCounts(
        pinLen: pinLen,
        aliasLen: aliasLen,
        maxPins: maxPins,
      ),
    );
    if (counts.length != 2 || counts[0] != want[0] || counts[1] != want[1]) {
      throw ToolActivityPinsPlanError('trim mismatch: $counts');
    }
  }

  void _trim() {
    _validateTrim(_pins.length, _aliases.length);
    while (_pins.length > maxPins) {
      _pins.remove(_pins.keys.first);
    }
    while (_aliases.length > maxPins) {
      _aliases.remove(_aliases.keys.first);
    }
  }

  void mergeMissingFrom(ToolActivityGroupPins other) {
    final pinEntries = other._pins.entries.toList(growable: false);
    final aliasEntries = other._aliases.entries.toList(growable: false);
    List<int> wantPlan(
      Map<String, Object?> existing,
      List<MapEntry<String, Object?>> incoming,
    ) {
      final seen = {...existing.keys};
      return [
        for (var i = 0; i < incoming.length; i++)
          if (seen.add(incoming[i].key)) i,
      ];
    }

    final wantPins = wantPlan(
      _pins.cast<String, Object?>(),
      pinEntries.cast<MapEntry<String, Object?>>(),
    );
    final wantAliases = wantPlan(
      _aliases.cast<String, Object?>(),
      aliasEntries.cast<MapEntry<String, Object?>>(),
    );
    // Compute+validate both plans before any merge mutation.
    final pinPlan = _toolPinsPlan(
      () => rust_pins.pinsMergePlan(
        existing: _pins.keys.toList(growable: false),
        incoming: [for (final entry in pinEntries) entry.key],
      ),
    );
    final aliasPlan = _toolPinsPlan(
      () => rust_pins.pinsMergePlan(
        existing: _aliases.keys.toList(growable: false),
        incoming: [for (final entry in aliasEntries) entry.key],
      ),
    );
    if (pinPlan.length != wantPins.length ||
        pinPlan.asMap().entries.any((e) => e.value != wantPins[e.key]) ||
        aliasPlan.length != wantAliases.length ||
        aliasPlan.asMap().entries.any((e) => e.value != wantAliases[e.key])) {
      throw ToolActivityPinsPlanError('merge mismatch');
    }
    _validateTrim(
      _pins.length + pinPlan.length,
      _aliases.length + aliasPlan.length,
    );
    for (final index in pinPlan) {
      final entry = pinEntries[index];
      _pins.putIfAbsent(entry.key, () => entry.value);
    }
    for (final index in aliasPlan) {
      final entry = aliasEntries[index];
      _aliases.putIfAbsent(entry.key, () => entry.value);
    }
    _trim();
  }

  /// Share identity with another visit without importing its manual choices.
  void inheritAliasesFrom(ToolActivityGroupPins other) {
    for (final entry in other._aliases.entries) {
      alias(entry.key, entry.value);
    }
  }

  /// Forgets every choice, for when the conversation itself is replaced.
  void clear() {
    _pins.clear();
    _aliases.clear();
  }

  int get length => _pins.length;
}
