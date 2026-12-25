/// Ordinary-chat mention tokenisation and exact local roster resolution.
/// Mentions are insert-only today: the picker inserts `@name` text and no
/// send path dispatches to a mentioned agent (see mention_mode.dart; the
/// dispatch-mode decision is pending). The legacy annotation helper
/// remains for decoding and regression coverage of previously saved prompts.
library;

class AgentMentionResolutionException implements Exception {
  const AgentMentionResolutionException();
}

/// Valid local profile handle (same grammar as bot profile ids).
final _validHandle = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$');

/// A roster row is local only when provenance is explicitly local:
/// `remoteSource` must be absent/false (a string "true" is not local)
/// and no connection id may be attached.
bool _isLocalRow(Map row) =>
    (row['remoteSource'] == null || row['remoteSource'] == false) &&
    row['connectionId'] == null;

/// Fan-out cap: one message never resolves to more mentioned agents
/// than the picker can show, however many handles were pasted.
const maxResolvedMentions = 4;

/// Roster rows kept for the picker; a hostile/broken server cannot make
/// the client retain an unbounded name list.
const maxMentionRosterNames = 256;

String publicAgentMentionText(String text) {
  const marker =
      '\n\n[@mentions resolved from the Bot Mode roster — the user is referring to: ';
  const ending =
      'If this session has no message_agent tool, agent messaging is unavailable here — say so.]';
  final start = text.lastIndexOf(marker);
  if (start >= 0 && text.endsWith(ending)) return text.substring(0, start);
  const explicitMarker = '\n\n[Ares inline bot turns: ';
  const explicitEnd = 'Their replies appear separately in this chat.]';
  final explicitStart = text.lastIndexOf(explicitMarker);
  return explicitStart >= 0 && text.endsWith(explicitEnd)
      ? text.substring(0, explicitStart)
      : text;
}

/// Insert-only @-picker names: valid profile names prefix-matching [query].
/// A query with `:` or `/` belongs to reference/path completion, so no
/// mention rows. Case-insensitive duplicates are ambiguous and dropped.
List<String> filterMentionNames(List<String> names, String query) {
  if (query.contains(':') || query.contains('/')) return const [];
  final valid = _validHandle;
  final counts = <String, int>{};
  for (final name in names) {
    if (valid.hasMatch(name)) {
      counts[name.toLowerCase()] = (counts[name.toLowerCase()] ?? 0) + 1;
    }
  }
  final needle = query.toLowerCase();
  return [
    for (final name in names)
      if (valid.hasMatch(name) &&
          counts[name.toLowerCase()] == 1 &&
          name.toLowerCase().startsWith(needle))
        name,
  ].take(4).toList();
}

/// Picker names from a `profiles.list` roster payload: local profiles only
/// (remote/connection rows are not mentionable here), valid handles only,
/// `default` shown as `@hermes` when no real `hermes` profile exists, and
/// case-insensitive duplicates dropped as ambiguous. Order is roster order.
/// A malformed payload yields no names; the picker stays reference-only.
List<String> mentionNamesFromRoster(Map<String, dynamic> roster) {
  final raw = roster['profiles'];
  // Fail closed on a hostile/broken roster instead of truncating:
  // truncation could hide an ambiguous duplicate in the tail.
  if (raw is! List || raw.length > 1024 || raw.any((row) => row is! Map)) {
    return const [];
  }
  final rows = raw.whereType<Map>().where(_isLocalRow).toList();
  final hermesTaken = rows.any(
    (r) =>
        r['name'] is String && (r['name'] as String).toLowerCase() == 'hermes',
  );
  final valid = _validHandle;
  final counts = <String, int>{};
  final names = <String>[];
  for (final row in rows) {
    final name = row['name'];
    if (name is! String || !valid.hasMatch(name)) continue;
    final shown = name.toLowerCase() == 'default' && !hermesTaken
        ? 'hermes'
        : name;
    names.add(shown);
    counts[shown.toLowerCase()] = (counts[shown.toLowerCase()] ?? 0) + 1;
  }
  return [
    for (final name in names)
      if (counts[name.toLowerCase()] == 1) name,
  ].take(maxMentionRosterNames).toList();
}

class AgentMentionToken {
  const AgentMentionToken(this.start, this.end, this.handle);
  final int start;
  final int end;
  final String handle;
}

Iterable<AgentMentionToken> agentMentionTokens(String text) sync* {
  final code = RegExp(r'```[\s\S]*?```|`[^`\n]*`').allMatches(text).toList();
  for (final m in RegExp(
    r'(^|[\s(\[{])@([a-zA-Z0-9][a-zA-Z0-9_-]{0,63})',
  ).allMatches(text)) {
    final start = m.start + m.group(1)!.length;
    if (code.any((c) => start >= c.start && start < c.end)) continue;
    // Never treat a qualified/foreign identity or an email as a local tag.
    if (m.end < text.length && text[m.end] == '@') continue;
    // Overlong handle: reject whole token, never truncate to a roster name.
    if (m.end < text.length && RegExp(r'[a-zA-Z0-9_-]').hasMatch(text[m.end])) {
      continue;
    }
    // Sentence punctuation is not part of the handle: "halo @zaki."
    // mentions zaki. Trim trailing separators the greedy charset ate.
    var handle = m.group(2)!;
    var end = m.end;
    while (handle.length > 1 &&
        (handle.endsWith('.') ||
            handle.endsWith(':') ||
            handle.endsWith('-') ||
            handle.endsWith('_'))) {
      handle = handle.substring(0, handle.length - 1);
      end--;
    }
    yield AgentMentionToken(start, end, handle);
  }
}

List<Map<String, dynamic>> resolveAgentMentionProfiles(
  String text,
  Map<String, dynamic> roster, {
  String? activeProfile,
}) {
  final raw = roster['profiles'];
  if (raw is! List || raw.length > 1024 || raw.any((row) => row is! Map)) {
    throw const FormatException('Invalid agent roster');
  }
  final rows = raw.whereType<Map>().where(_isLocalRow).toList();
  final hermesTaken = rows.any(
    (r) =>
        r['name'] is String && (r['name'] as String).toLowerCase() == 'hermes',
  );
  final byHandle = <String, Map?>{};
  for (final row in rows) {
    final name = row['name'];
    if (name is! String || !_validHandle.hasMatch(name)) {
      continue;
    }
    final handle = name.toLowerCase() == 'default' && !hermesTaken
        ? 'hermes'
        : name;
    for (final form in {name.toLowerCase(), handle.toLowerCase()}) {
      if (byHandle.containsKey(form)) {
        byHandle[form] = null;
      } else {
        byHandle[form] = row;
      }
    }
  }
  final seen = <String>{};
  final resolved = <Map<String, dynamic>>[];
  final active = activeProfile?.toLowerCase();
  for (final token in agentMentionTokens(text)) {
    if (resolved.length >= maxResolvedMentions) break;
    final row = byHandle[token.handle.toLowerCase()];
    final name = row?['name'];
    if (name is! String || !seen.add(name)) continue;
    // Self-mention is excluded case-insensitively and through the
    // default<->hermes alias, so it can never loop back to the sender.
    final handle = name.toLowerCase() == 'default' && !hermesTaken
        ? 'hermes'
        : name.toLowerCase();
    if (active != null && (name.toLowerCase() == active || handle == active)) {
      continue;
    }
    resolved.add(Map<String, dynamic>.from(row!));
  }
  return resolved;
}

/// Legacy annotation decoder/contract, retained for old saved prompts.
String identifyAgentMentions(
  String text,
  Map<String, dynamic> roster, {
  String? activeProfile,
}) {
  final rows = resolveAgentMentionProfiles(
    text,
    roster,
    activeProfile: activeProfile,
  );
  // Same local-only rule as the resolver: a remote 'hermes' must not
  // change the handle written for a local 'default'.
  final hermesTaken = (roster['profiles'] as List)
      .whereType<Map>()
      .where(_isLocalRow)
      .any(
        (r) =>
            r['name'] is String &&
            (r['name'] as String).toLowerCase() == 'hermes',
      );
  final lines = <String>[];
  for (final row in rows) {
    final name = row['name'] as String;
    final handle = name.toLowerCase() == 'default' && !hermesTaken
        ? 'hermes'
        : name;
    lines.add(
      '@$handle = agent profile "$name" (message_agent target: "$handle")',
    );
  }
  if (lines.isEmpty) return text;
  return '$text\n\n[@mentions resolved from the Bot Mode roster — the user is referring to: ${lines.join('; ')}. If they want one of these agents contacted, compose your own message and send it with your message_agent tool; never forward the user’s text verbatim. If this session has no message_agent tool, agent messaging is unavailable here — say so.]';
}
