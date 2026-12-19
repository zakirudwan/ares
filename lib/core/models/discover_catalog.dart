/// Read-only Discover catalog model.
///
/// Browse-only by construction: no install/uninstall/enable API, no repo,
/// download URL, command, env field or approval state. Catalog text is
/// untrusted display data; parsing is strict (no type coercion), bounded,
/// and strips control/bidi characters. Install, if ever approved, stays
/// behind the existing backend-resolved catalog flow with explicit consent.
library;

/// Bundled catalog kind rendered by the Discover page. Distinct from
/// the dormant directory taxonomy DiscoverDirectoryKind
/// (plugin/tool/skill) in nextgen/data/discover/discover_models.dart.
enum DiscoverKind { skill, plugin, connector }

final class DiscoverEntry {
  DiscoverEntry({
    required this.id,
    required this.kind,
    required this.name,
    this.description = '',
    this.category = '',
    List<String> tags = const [],
    this.author,
    this.version,
    this.source,
  }) : tags = List.unmodifiable(tags);

  final String id;
  final DiscoverKind kind;
  final String name;
  final String description;
  final String category;
  final List<String> tags;
  final String? author;
  final String? version;

  /// Unverified owner/name display label, shown next to the display
  /// name. Format-checked; authenticates nothing.
  final String? source;
}

final class DiscoverCatalog {
  DiscoverCatalog({
    required List<DiscoverEntry> entries,
    required this.dropped,
    required this.truncated,
  }) : entries = List.unmodifiable(entries);

  final List<DiscoverEntry> entries;

  /// Rows rejected as malformed/duplicate/unknown-kind.
  final int dropped;

  /// True when input exceeded the caps; UI must say so honestly.
  final bool truncated;

  static const int maxEntries = 500;
  static const int maxRowsScanned = 4096;

  static final RegExp _idRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$');
  static final RegExp _badChars = RegExp(
    '[\u0000-\u001f\u007f\u061c\u200b-\u200f\u202a-\u202e\u2060\u2066-\u2069\ufeff]',
  );

  /// Parses `{"schema":1,"items":[...]}`. Envelope errors fail loud;
  /// malformed rows are dropped and counted, never coerced.
  static DiscoverCatalog fromResult(Object? result) {
    if (result is! Map) {
      throw const FormatException('discover catalog: envelope not a map');
    }
    if (result['schema'] is! int || result['schema'] != 1) {
      throw const FormatException('discover catalog: unsupported schema');
    }
    final items = result['items'];
    if (items is! List) {
      throw const FormatException('discover catalog: items not a list');
    }
    final entries = <DiscoverEntry>[];
    final seen = <String>{};
    var dropped = 0;
    var truncated = items.length > maxRowsScanned;
    final scanned = items.length > maxRowsScanned
        ? items.sublist(0, maxRowsScanned)
        : items;
    for (final row in scanned) {
      if (entries.length >= maxEntries) {
        truncated = true;
        break;
      }
      final entry = _parseRow(row);
      if (entry == null) {
        dropped++;
        continue;
      }
      final key = '${entry.kind.name}:${entry.id.toLowerCase()}';
      if (!seen.add(key)) {
        dropped++;
        continue;
      }
      entries.add(entry);
    }
    return DiscoverCatalog(
      entries: entries,
      dropped: dropped,
      truncated: truncated,
    );
  }

  static DiscoverEntry? _parseRow(Object? row) {
    if (row is! Map) return null;
    final id = row['id'];
    final kindRaw = row['kind'];
    final nameRaw = row['name'];
    if (id is! String || !_idRe.hasMatch(id)) return null;
    final kind = switch (kindRaw) {
      'skill' => DiscoverKind.skill,
      'plugin' => DiscoverKind.plugin,
      'connector' => DiscoverKind.connector,
      _ => null,
    };
    if (kind == null) return null;
    final name = _clean(nameRaw, 120);
    if (name == null || name.isEmpty) return null;
    return DiscoverEntry(
      id: id,
      kind: kind,
      name: name,
      description: _clean(row['description'], 500) ?? '',
      category: _clean(row['category'], 64) ?? '',
      tags: _tags(row['tags']),
      author: _clean(row['author'], 120),
      version: _clean(row['version'], 64),
      source: _source(row['source']),
    );
  }

  /// Strict string: non-String -> null; strips control/bidi/zero-width,
  /// collapses whitespace, truncates by runes with an ellipsis.
  static String? _clean(Object? value, int maxRunes) {
    if (value is! String) return null;
    final raw = value.length > maxRunes * 8
        ? value.substring(0, maxRunes * 8)
        : value;
    var text = raw.replaceAll(_badChars, ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    final runes = text.runes.toList();
    if (runes.length > maxRunes) {
      text = '${String.fromCharCodes(runes.take(maxRunes - 1))}…';
    }
    return text;
  }

  static final RegExp _sourceRe = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$',
  );

  /// Unverified display label only; format-checked so it cannot carry
  /// markup, URLs or traversal. It authenticates nothing.
  static String? _source(Object? value) {
    final text = _clean(value, 160);
    if (text == null || !_sourceRe.hasMatch(text)) return null;
    return text;
  }

  static List<String> _tags(Object? value) {
    if (value is! List) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final item in value.take(64)) {
      if (out.length >= 16) break;
      final tag = _clean(item, 64);
      if (tag == null) continue;
      if (seen.add(tag.toLowerCase())) out.add(tag);
    }
    return out;
  }

  /// Local, deterministic filter. No network, no history, no tracking.
  List<DiscoverEntry> filter(String query, {DiscoverKind? kind}) {
    final q = query.trim().toLowerCase();
    return List.unmodifiable(
      entries.where((e) {
        if (kind != null && e.kind != kind) return false;
        if (q.isEmpty) return true;
        return e.name.toLowerCase().contains(q) ||
            e.description.toLowerCase().contains(q) ||
            e.category.toLowerCase().contains(q) ||
            (e.author?.toLowerCase().contains(q) ?? false) ||
            (e.source?.toLowerCase().contains(q) ?? false) ||
            e.id.toLowerCase().contains(q) ||
            e.kind.name.contains(q) ||
            e.tags.any((t) => t.toLowerCase().contains(q));
      }),
    );
  }
}
