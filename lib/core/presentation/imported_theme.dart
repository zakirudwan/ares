/// Offline import of VS Code workbench colours. No filesystem, extension host,
/// network, or path resolver is involved. Persist the projection, not the file.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart' show getCrc32;
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show compute, immutable;
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/hermes_theme.dart' show ImportedThemeSeeds, foregroundFor;

import '../../src/rust/api/imported_theme.dart' as rust_it;
import '../../src/rust/frb_generated.dart' show RustLib;

// Latched after the first native failure; cleared only when init lands.
// A twice-init error means Rust is already up, so the latch clears then too
// only if the original failure was the uninitialized library.
bool _itNativeFailed = false;
void _itNoteFailure(Object error) {
  if (_itNativeFailed) return;
  _itNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _itNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _itNativeFailed = false;
      });
}

bool _itBool(bool Function() call, bool Function() fallback) {
  if (_itNativeFailed) return fallback();
  try {
    return call();
  } catch (e) {
    _itNoteFailure(e);
    return fallback();
  }
}

int _itCode(Object Function() call, int Function() fallback) {
  if (_itNativeFailed) return fallback();
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    _itNoteFailure(e);
    return fallback();
  }
}

/// Opaque, flattened sRGB colours. The role names are also storage keys.
enum ImportedThemeColor {
  background,
  foreground,
  accent,
  raised,
  card,
  sidebar,
  border,
  input,
  mutedForeground,
  error,
}

/// A single immutable, single-brightness variant. IDs aren't display names.
@immutable
final class ImportedTheme {
  ImportedTheme._(
    this.id,
    this.label,
    this.source,
    this.brightness,
    Map<ImportedThemeColor, Color> colors,
  ) : colors = Map.unmodifiable(colors);

  final String id;
  final String label;

  /// Publisher.extension for Marketplace packages; a generic label for JSON.
  final String source;
  final Brightness brightness;
  final Map<ImportedThemeColor, Color> colors;
  Color operator [](ImportedThemeColor role) => colors[role]!;

  Map<String, Object> _record() => {
    'id': id,
    'label': label,
    'source': source,
    'brightness': brightness.name,
    'colors': {
      for (final r in ImportedThemeColor.values) r.name: this[r].toARGB32(),
    },
  };
}

/// In a picker use `withData: false, withReadStream: true`, then [parseStream].
/// A successful call returns all contributed variants in manifest order; show a
/// choice before saving. Failure is atomic and malformed input throws
/// [FormatException]. Picker I/O errors are propagated separately.
abstract final class ImportedThemeParser {
  static const maxVsixBytes = 16 * 1024 * 1024;
  static const maxJsonBytes = 1024 * 1024;
  static const maxManifestBytes = 256 * 1024;
  static const maxEntries = 1024;
  static const maxVariants = 32;
  static const maxDeclaredBytes = 64 * 1024 * 1024;
  static const maxSelectedBytes = 8 * 1024 * 1024;

  /// Returns the cap for this picker *basename*, or throws for unsupported input.
  static int byteLimit(String fileName) {
    if (_itBool(
      () => rust_it.itNameInvalid(
        empty: fileName.isEmpty,
        len: fileName.length,
        bad: fileName.contains(RegExp(r'[/\\:\x00-\x1f\x7f]')),
      ),
      () =>
          fileName.isEmpty ||
          fileName.length > 255 ||
          fileName.contains(RegExp(r'[/\\:\x00-\x1f\x7f]')),
    )) {
      throw const FormatException('Expected a local theme filename.');
    }
    final name = fileName.toLowerCase();
    final code = _itCode(
      () => rust_it.itByteLimitCode(
        vsix: name.endsWith('.vsix'),
        json: _jsonName(name),
      ),
      () => name.endsWith('.vsix') ? 0 : (_jsonName(name) ? 1 : 2),
    );
    if (code == 0) return maxVsixBytes;
    if (code == 1) return maxJsonBytes;
    throw const FormatException('Choose a .vsix, .json or .jsonc theme.');
  }

  /// Checks advertised size before subscribing and every actual chunk before
  /// copying. On native platforms decoding/inflation runs off the UI isolate.
  static Future<List<ImportedTheme>> parseStream(
    String fileName,
    Stream<List<int>> stream, {
    int? declaredSize,
  }) async {
    final limit = byteLimit(fileName);
    if (_itBool(
      () => rust_it.itDeclaredInvalid(
        present: declaredSize != null,
        size: declaredSize ?? 0,
        limit: limit,
      ),
      () => declaredSize != null && (declaredSize <= 0 || declaredSize > limit),
    )) {
      throw const FormatException('Theme file is empty or too large.');
    }
    final bytes = BytesBuilder();
    await for (final chunk in stream) {
      if (_itBool(
        () => rust_it.itChunkExceeds(
          chunk: chunk.length,
          cap: declaredSize ?? limit,
          have: bytes.length,
        ),
        () => chunk.length > (declaredSize ?? limit) - bytes.length,
      )) {
        throw const FormatException('Theme file exceeds its size limit.');
      }
      bytes.add(chunk);
    }
    if (_itBool(
      () => rust_it.itIncomplete(
        present: declaredSize != null,
        have: bytes.length,
        declared: declaredSize ?? 0,
      ),
      () => declaredSize != null && bytes.length != declaredSize,
    )) {
      throw const FormatException('Incomplete theme file.');
    }
    return compute(_parsePicked, (
      fileName,
      bytes.takeBytes(),
    ), debugLabel: 'theme-import');
  }

  /// Synchronous API for bytes already in bounded memory or a worker isolate.
  static List<ImportedTheme> parse(String fileName, Uint8List bytes) {
    final limit = byteLimit(fileName);
    if (_itBool(
      () => rust_it.itParseInvalid(
        empty: bytes.isEmpty,
        len: bytes.length,
        limit: limit,
      ),
      () => bytes.isEmpty || bytes.length > limit,
    )) {
      throw const FormatException('Theme file is empty or too large.');
    }
    if (_itCode(
          () => rust_it.itParseRoute(
            vsix: fileName.toLowerCase().endsWith('.vsix'),
          ),
          () => fileName.toLowerCase().endsWith('.vsix') ? 0 : 1,
        ) ==
        0) {
      return List.unmodifiable(_variants(_Vsix(bytes), fileName));
    }
    final raw = _jsonObject(bytes);
    return List.unmodifiable([
      _convert(raw, fallback: _stem(fileName), source: 'Local JSON'),
    ]);
  }
}

List<ImportedTheme> _parsePicked((String, Uint8List) request) =>
    ImportedThemeParser.parse(request.$1, request.$2);

bool _jsonName(String name) =>
    name.toLowerCase().endsWith('.json') ||
    name.toLowerCase().endsWith('.jsonc');
String _stem(String name) => name.substring(0, name.lastIndexOf('.'));

String? _text(Object? value) {
  final bad =
      value is String &&
      value.contains(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]'));
  if (_itBool(
    () => rust_it.itTextInvalid(
      isString: value is String,
      empty: value is String && value.isEmpty,
      len: value is String ? value.length : 0,
      bad: bad,
    ),
    () => value is! String || value.isEmpty || value.length > 128 || bad,
  )) {
    return null;
  }
  final label = (value as String).trim();
  return _itBool(
        () => rust_it.itTextEmpty(trimEmpty: label.isEmpty),
        () => label.isEmpty,
      )
      ? null
      : label;
}

List<ImportedTheme> _variants(_Vsix zip, String fileName) {
  final manifest = _jsonObject(
    zip.read('extension/package.json', ImportedThemeParser.maxManifestBytes),
  );
  final contributes = manifest['contributes'];
  final themes = contributes is Map ? contributes['themes'] : null;
  if (_itBool(
    () => rust_it.itThemesInvalid(
      isList: themes is List,
      empty: themes is List && themes.isEmpty,
      len: themes is List ? themes.length : 0,
    ),
    () =>
        themes is! List ||
        themes.isEmpty ||
        themes.length > ImportedThemeParser.maxVariants,
  )) {
    throw const FormatException(
      'Expected a bounded list of contributed colour themes.',
    );
  }
  final publisher = _text(manifest['publisher']);
  final extension = _text(manifest['name']);
  final source =
      _text([?publisher, ?extension].join('.')) ??
      _text(_stem(fileName)) ??
      'Local VSIX';
  final paths = <String>{};
  final variants = <({String path, String? label, String? type})>[];
  var selectedBytes = 0;
  for (final item in themes as List) {
    if (_itBool(
      () => rust_it.itItemInvalid(
        isMap: item is Map,
        pathString: item is Map && item['path'] is String,
      ),
      () => item is! Map || item['path'] is! String,
    )) {
      throw const FormatException('Invalid contributed theme.');
    }
    var path = (item as Map)['path'] as String;
    if (path.startsWith('./')) path = path.substring(2);
    final added = paths.add(path);
    if (_itBool(
      () => rust_it.itPathInvalid(
        safe: _safePath(path),
        json: _jsonName(path),
        isPackage: path == 'package.json',
        added: added,
      ),
      () =>
          !_safePath(path) ||
          !_jsonName(path) ||
          path == 'package.json' ||
          !added,
    )) {
      throw const FormatException(
        'Invalid or duplicate contributed theme path.',
      );
    }
    final part = zip.part('extension/$path', ImportedThemeParser.maxJsonBytes);
    selectedBytes += part.size;
    if (_itBool(
      () => rust_it.itSelectedExceeds(total: selectedBytes),
      () => selectedBytes > ImportedThemeParser.maxSelectedBytes,
    )) {
      throw const FormatException(
        'Contributed themes exceed the import budget.',
      );
    }
    variants.add((
      path: path,
      label: _text(item['label']),
      type: _text(item['uiTheme']),
    ));
  }
  return [
    for (final v in variants)
      _convert(
        _jsonObject(
          zip.read('extension/${v.path}', ImportedThemeParser.maxJsonBytes),
        ),
        fallback: _stem(v.path.split('/').last),
        label: v.label,
        type: v.type,
        source: source,
        identity: [
          'vsix',
          publisher,
          extension,
          if (extension == null) fileName,
          v.path,
        ],
      ),
  ];
}

// JSONC comments and trailing commas are recognised only outside strings.
// Bound structure before jsonDecode creates nested lists/maps, including for
// ignored tokenColors, contributes, and restored preference payloads.
Map<String, dynamic> _jsonObject(Uint8List bytes) {
  try {
    return _decodeObject(utf8.decode(bytes));
  } on FormatException {
    throw const FormatException('Invalid or overly complex theme JSON.');
  }
}

Map<String, dynamic> _decodeObject(String text) {
  final units = Uint16List.fromList(text.codeUnits);
  var depth = 0, tokens = 0, previous = -1, beforePrevious = -1;
  var inString = false;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (inString) {
      if (c == 92) {
        i++;
      } else if (c == 34) {
        inString = false;
      }
      continue;
    }
    if (c == 32 || c == 10 || c == 13 || c == 9) continue;
    if (c == 47 && i + 1 < units.length) {
      final next = units[i + 1];
      if (next == 47) {
        while (i < units.length && units[i] != 10 && units[i] != 13) {
          units[i++] = 32;
        }
        i--;
        continue;
      }
      if (next == 42) {
        units[i++] = 32;
        units[i++] = 32;
        while (i + 1 < units.length &&
            !(units[i] == 42 && units[i + 1] == 47)) {
          units[i++] = 32;
        }
        if (i + 1 >= units.length) {
          throw const FormatException('Unterminated comment.');
        }
        units[i++] = 32;
        units[i] = 32;
        continue;
      }
    }
    if (c == 34) {
      inString = true;
    }
    if (c == 123 || c == 91) {
      depth++;
      tokens++;
    }
    if (c == 44 || c == 58) tokens++;
    if (c == 125 || c == 93) {
      if (_itBool(
        () => rust_it.itTrailingComma(
          prev: previous,
          before: beforePrevious,
          prevComma: previous >= 0 && units[previous] == 44,
          beforeBad:
              beforePrevious >= 0 &&
              const {44, 58, 91, 123}.contains(units[beforePrevious]),
        ),
        () =>
            previous >= 0 &&
            units[previous] == 44 &&
            beforePrevious >= 0 &&
            !const {44, 58, 91, 123}.contains(units[beforePrevious]),
      )) {
        units[previous] = 32;
      }
      depth--;
    }
    if (_itBool(
      () => rust_it.itJsonComplex(depth: depth, tokens: tokens),
      () => depth < 0 || depth > 64 || tokens > 65536,
    )) {
      throw const FormatException('JSON too complex.');
    }
    beforePrevious = previous;
    previous = i;
  }
  final decoded = jsonDecode(String.fromCharCodes(units));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object.');
  }
  return decoded;
}

const _keys = <ImportedThemeColor, List<String>>{
  ImportedThemeColor.background: [
    'editor.background',
    'editorPane.background',
    'editorGroup.background',
  ],
  ImportedThemeColor.foreground: ['editor.foreground', 'foreground'],
  ImportedThemeColor.accent: [
    'button.background',
    'textLink.activeForeground',
    'textLink.foreground',
    'activityBarBadge.background',
    'badge.background',
    'progressBar.background',
    'pickerGroup.foreground',
    'list.highlightForeground',
    'editorLink.activeForeground',
    'focusBorder',
    'tab.activeBorder',
    'statusBarItem.remoteBackground',
  ],
  ImportedThemeColor.raised: [
    'editorWidget.background',
    'dropdown.background',
    'menu.background',
    'quickInput.background',
    'editorSuggestWidget.background',
  ],
  ImportedThemeColor.card: [
    'sideBarSectionHeader.background',
    'tab.inactiveBackground',
    'editorGroupHeader.tabsBackground',
  ],
  ImportedThemeColor.sidebar: ['sideBar.background', 'activityBar.background'],
  ImportedThemeColor.border: [
    'panel.border',
    'editorGroup.border',
    'sideBar.border',
    'contrastBorder',
    'widget.border',
    'input.border',
  ],
  ImportedThemeColor.input: [
    'input.background',
    'dropdown.background',
    'quickInput.background',
  ],
  ImportedThemeColor.mutedForeground: [
    'descriptionForeground',
    'editorLineNumber.foreground',
    'tab.inactiveForeground',
    'disabledForeground',
  ],
  ImportedThemeColor.error: [
    'editorError.foreground',
    'errorForeground',
    'editorOverviewRuler.errorForeground',
    'notificationsErrorIcon.foreground',
  ],
};

Color? _hex(Object? raw) {
  final trimmed = raw is String ? raw.trim() : '';
  final matched = RegExp(
    r'^#(?:[a-fA-F0-9]{3,4}|[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$',
  ).hasMatch(trimmed);
  if (_itBool(
    () => rust_it.itHexInvalid(
      isString: raw is String,
      len: raw is String ? raw.length : 0,
      matched: matched,
    ),
    () => raw is! String || raw.length > 16 || !matched,
  )) {
    return null;
  }
  var rgb = trimmed.substring(1);
  if (_itBool(
    () => rust_it.itHexExpand(len: rgb.length),
    () => rgb.length <= 4,
  )) {
    rgb = rgb.split('').map((c) => '$c$c').join();
  }
  if (_itBool(
    () => rust_it.itHexAlpha(len: rgb.length),
    () => rgb.length == 6,
  )) {
    rgb += 'ff';
  }
  return _imported(
    int.parse(rgb.substring(6) + rgb.substring(0, 6), radix: 16),
  );
}

/// The one constructor for imported colours. Every value it builds is user
/// data: a hex code from the theme file, a blend of two of its colours, or a
/// colour read back from the saved import.
Color _imported(int argb) => Color(argb);

Color _mix(Color a, Color b, double amount) =>
    _imported(Color.lerp(a, b, amount)!.toARGB32());
Color _readableAccent(Color accent, Color sidebar) {
  final bg = sidebar.computeLuminance() + 0.05;
  bool passes(Color c) {
    final fg = c.computeLuminance() + 0.05;
    return _itBool(
      () => rust_it.itContrastPasses(fg: fg, bg: bg),
      () => (fg > bg ? fg / bg : bg / fg) >= 4.5,
    );
  }

  if (passes(accent)) return accent;
  final target = foregroundFor(sidebar);
  for (
    var i = 1;
    _itBool(() => rust_it.itAccentStep(i: i), () => i < 32);
    i++
  ) {
    final c = _mix(accent, target, i / 32);
    if (passes(c)) return c;
  }
  return target;
}

ImportedTheme _convert(
  Map<String, dynamic> raw, {
  required String fallback,
  required String source,
  String? label,
  String? type,
  List<Object?>? identity,
}) {
  final colors = raw['colors'];
  if (_itBool(
    () => rust_it.itColorsInvalid(isMap: colors is Map),
    () => colors is! Map,
  )) {
    throw const FormatException('Theme has no workbench colours.');
  }
  final hits = <ImportedThemeColor, Color>{};
  for (final role in _keys.entries) {
    for (final key in role.value) {
      final color = _hex((colors as Map)[key]);
      if (color != null) {
        hits[role.key] = color;
        break;
      }
    }
  }
  if (_itBool(
    () => rust_it.itHitsEmpty(empty: hits.isEmpty),
    () => hits.isEmpty,
  )) {
    throw const FormatException('Theme has no supported workbench colours.');
  }
  final backgroundHit = hits[ImportedThemeColor.background];
  final opaqueBg = backgroundHit == null
      ? null
      : Color.alphaBlend(backgroundHit, ImportedThemeSeeds.backdrop);
  final mode = type ?? _text(raw['type']);
  final modeName = mode?.toLowerCase();
  final dark = _itBool(
    () => rust_it.itDarkCode(
      light: modeName == 'vs' || modeName == 'light' || modeName == 'hc-light',
      dark:
          modeName == 'vs-dark' ||
          modeName == 'dark' ||
          modeName == 'hc' ||
          modeName == 'hc-black',
      luminance: opaqueBg?.computeLuminance() ?? 0,
    ),
    () => switch (modeName) {
      'vs' || 'light' || 'hc-light' => false,
      'vs-dark' || 'dark' || 'hc' || 'hc-black' => true,
      _ => (opaqueBg?.computeLuminance() ?? 0) < 0.4,
    },
  );
  final bg = opaqueBg ?? ImportedThemeSeeds.background(dark: dark);
  Color take(ImportedThemeColor role, Color fallback) {
    final picked = hits[role];
    return _itBool(
          () => rust_it.itTakeFallback(pickedNull: picked == null),
          () => picked == null,
        )
        ? fallback
        : _imported(Color.alphaBlend(picked!, bg).toARGB32());
  }

  final fg = take(
    ImportedThemeColor.foreground,
    ImportedThemeSeeds.foreground(dark: dark),
  );
  final sidebar = take(
    ImportedThemeColor.sidebar,
    _mix(bg, fg, dark ? .02 : .012),
  );
  final palette = {
    ImportedThemeColor.background: bg,
    ImportedThemeColor.foreground: fg,
    ImportedThemeColor.sidebar: sidebar,
    ImportedThemeColor.accent: _readableAccent(
      take(ImportedThemeColor.accent, _mix(fg, bg, .55)),
      sidebar,
    ),
    ImportedThemeColor.card: take(
      ImportedThemeColor.card,
      _mix(bg, fg, dark ? .04 : .025),
    ),
    ImportedThemeColor.raised: take(
      ImportedThemeColor.raised,
      _mix(bg, fg, dark ? .08 : .05),
    ),
    ImportedThemeColor.border: take(
      ImportedThemeColor.border,
      _mix(bg, fg, dark ? .16 : .14),
    ),
    ImportedThemeColor.input: take(
      ImportedThemeColor.input,
      _mix(bg, fg, dark ? .1 : .06),
    ),
    ImportedThemeColor.mutedForeground: take(
      ImportedThemeColor.mutedForeground,
      _mix(fg, bg, .45),
    ),
    ImportedThemeColor.error: take(
      ImportedThemeColor.error,
      ImportedThemeSeeds.error,
    ),
  };
  final name =
      label ?? _text(raw['name']) ?? _text(fallback) ?? 'VS Code Theme';
  final key =
      identity ??
      [
        'json',
        name,
        dark,
        for (final r in ImportedThemeColor.values) palette[r]!.toARGB32(),
      ];
  final id = 'vsc-${sha256.convert(utf8.encode(jsonEncode(key)))}';
  return ImportedTheme._(
    id,
    name,
    source,
    dark ? Brightness.dark : Brightness.light,
    palette,
  );
}

bool _safePath(String name) {
  final bad = name.contains(RegExp(r'[\\:%?#\x00-\x1f\x7f]'));
  final badPart = name
      .split('/')
      .any((part) => part.isEmpty || part == '.' || part == '..');
  return !_itBool(
    () => rust_it.itSafePathInvalid(
      empty: name.isEmpty,
      len: name.length,
      bad: bad,
      badPart: badPart,
    ),
    () => name.isEmpty || name.length > 1024 || bad || badPart,
  );
}

typedef _ZipPart = ({
  int offset,
  int compressed,
  int size,
  int method,
  int crc,
});

/// Mirrors the local Office reader's central/local preflight. ZipDecoder can
/// eagerly inflate symlinks: never construct an Archive from selected bytes.
final class _Vsix {
  _Vsix(this.bytes) : data = ByteData.sublistView(bytes) {
    _index();
  }
  final Uint8List bytes;
  final ByteData data;
  final parts = <String, _ZipPart>{};
  int u16(int p) => data.getUint16(p, Endian.little);
  int u32(int p) => data.getUint32(p, Endian.little);
  void range(int p, int size, int end) {
    if (p < 0 || size < 0 || p + size > end) {
      throw const FormatException('Invalid ZIP range.');
    }
  }

  void _index() {
    var end = bytes.length - 22;
    final earliest = bytes.length - 65557;
    for (; end >= 0 && end >= earliest; end--) {
      if (u32(end) == 0x06054b50 && end + 22 + u16(end + 20) == bytes.length) {
        break;
      }
    }
    if (_itBool(
      () => rust_it.itEocdMissing(end: end, earliest: earliest),
      () => end < 0 || end < earliest,
    )) {
      throw const FormatException('Missing ZIP directory.');
    }
    final count = u16(end + 10), directory = u32(end + 16);
    if (_itBool(
      () => rust_it.itDirectoryInvalid(
        count: count,
        disk: u16(end + 4),
        dirDisk: u16(end + 6),
        count2: u16(end + 8),
        dirEndOk: directory + u32(end + 12) == end,
      ),
      () =>
          count == 0 ||
          count > ImportedThemeParser.maxEntries ||
          u16(end + 4) != 0 ||
          u16(end + 6) != 0 ||
          u16(end + 8) != count ||
          directory + u32(end + 12) != end,
    )) {
      throw const FormatException('Invalid or oversized ZIP directory.');
    }
    var pos = directory, total = 0;
    final ranges = <({int start, int end})>[];
    for (var i = 0; i < count; i++) {
      range(pos, 46, end);
      if (u32(pos) != 0x02014b50) {
        throw const FormatException('Invalid ZIP entry.');
      }
      final flags = u16(pos + 8), method = u16(pos + 10), crc = u32(pos + 16);
      final compressed = u32(pos + 20),
          size = u32(pos + 24),
          nameLen = u16(pos + 28);
      final extraLen = u16(pos + 30),
          commentLen = u16(pos + 32),
          local = u32(pos + 42);
      final fileType = (u32(pos + 38) >> 16) & 0xf000;
      total += size;
      if (_itBool(
        () => rust_it.itEntryInvalid(
          flagsBad: flags & ~0x080e != 0,
          method: method,
          diskStart: u16(pos + 34),
          fileTypeOk: const {0, 0x4000, 0x8000}.contains(fileType),
          size: size,
          total: total,
          storedMismatch: method == 0 && compressed != size,
          nameLen: nameLen,
        ),
        () =>
            flags & ~0x080e != 0 ||
            (method != 0 && method != 8) ||
            u16(pos + 34) != 0 ||
            !const {0, 0x4000, 0x8000}.contains(fileType) ||
            size > ImportedThemeParser.maxVsixBytes ||
            total > ImportedThemeParser.maxDeclaredBytes ||
            (method == 0 && compressed != size) ||
            nameLen == 0 ||
            nameLen > 1024,
      )) {
        throw const FormatException('Unsupported or oversized ZIP entry.');
      }
      range(pos + 46, nameLen + extraLen + commentLen, end);
      _checkExtras(pos + 46 + nameLen, extraLen);
      final nameBytes = Uint8List.sublistView(
        bytes,
        pos + 46,
        pos + 46 + nameLen,
      );
      final name = utf8.decode(nameBytes);
      final dir = name.endsWith('/');
      if (_itBool(
        () => rust_it.itZipNameInvalid(
          safe: _safePath(dir ? name.substring(0, name.length - 1) : name),
          duplicate: parts.containsKey(name),
          dir: dir,
          typeDir: fileType == 0x4000,
          dosDir: u32(pos + 38) & 16 != 0,
        ),
        () =>
            !_safePath(dir ? name.substring(0, name.length - 1) : name) ||
            parts.containsKey(name) ||
            (!dir && (fileType == 0x4000 || u32(pos + 38) & 16 != 0)),
      )) {
        throw const FormatException('Unsafe or duplicate ZIP name.');
      }
      range(local, 30, directory);
      if (_itBool(
        () => rust_it.itLocalMismatch(
          sigOk: u32(local) == 0x04034b50,
          flagsEq: u16(local + 6) == flags,
          methodEq: u16(local + 8) == method,
          nameLenEq: u16(local + 26) == nameLen,
        ),
        () =>
            u32(local) != 0x04034b50 ||
            u16(local + 6) != flags ||
            u16(local + 8) != method ||
            u16(local + 26) != nameLen,
      )) {
        throw const FormatException('ZIP local header mismatch.');
      }
      final localExtra = u16(local + 28),
          offset = local + 30 + nameLen + localExtra;
      range(local + 30, nameLen + localExtra + compressed, directory);
      _checkExtras(local + 30 + nameLen, localExtra);
      for (var j = 0; j < nameLen; j++) {
        if (bytes[local + 30 + j] != nameBytes[j]) {
          throw const FormatException('ZIP filename mismatch.');
        }
      }
      var stop = offset + compressed;
      if (flags & 8 != 0) {
        range(stop, 12, directory);
        stop += _itCode(
          () => rust_it.itDescriptorSig(sig: u32(stop) == 0x08074b50),
          () => u32(stop) == 0x08074b50 ? 4 : 0,
        );
        range(stop, 12, directory);
        if (_itBool(
          () => rust_it.itDescriptorMismatch(
            crcEq: u32(stop) == crc,
            compEq: u32(stop + 4) == compressed,
            sizeEq: u32(stop + 8) == size,
          ),
          () =>
              u32(stop) != crc ||
              u32(stop + 4) != compressed ||
              u32(stop + 8) != size,
        )) {
          throw const FormatException('ZIP descriptor mismatch.');
        }
        stop += 12;
      } else if (_itBool(
        () => rust_it.itLocalSizeMismatch(
          crcEq: u32(local + 14) == crc,
          compEq: u32(local + 18) == compressed,
          sizeEq: u32(local + 22) == size,
        ),
        () =>
            u32(local + 14) != crc ||
            u32(local + 18) != compressed ||
            u32(local + 22) != size,
      )) {
        throw const FormatException('ZIP local size mismatch.');
      }
      parts[name] = (
        offset: offset,
        compressed: compressed,
        size: size,
        method: method,
        crc: crc,
      );
      ranges.add((start: local, end: stop));
      pos += 46 + nameLen + extraLen + commentLen;
    }
    if (_itBool(
      () => rust_it.itCountMismatch(pos: pos, end: end),
      () => pos != end,
    )) {
      throw const FormatException('ZIP count mismatch.');
    }
    ranges.sort((a, b) => a.start.compareTo(b.start));
    for (var i = 1; i < ranges.length; i++) {
      if (_itBool(
        () => rust_it.itOverlap(
          start: ranges[i].start,
          prevEnd: ranges[i - 1].end,
        ),
        () => ranges[i].start < ranges[i - 1].end,
      )) {
        throw const FormatException('Overlapping ZIP entries.');
      }
    }
  }

  void _checkExtras(int pos, int length) {
    final end = pos + length;
    while (pos < end) {
      range(pos, 4, end);
      if (_itBool(() => rust_it.itZip64(kind: u16(pos)), () => u16(pos) == 1)) {
        throw const FormatException('ZIP64 is not supported.');
      }
      final size = u16(pos + 2);
      range(pos + 4, size, end);
      pos += 4 + size;
    }
  }

  _ZipPart part(String name, int limit) {
    final p = parts[name];
    if (_itBool(
      () => rust_it.itPartInvalid(
        present: p != null,
        size: p?.size ?? 0,
        limit: limit,
      ),
      () => p == null || p.size == 0 || p.size > limit,
    )) {
      throw const FormatException('Missing or oversized theme document.');
    }
    return p!;
  }

  Uint8List read(String name, int limit) {
    final zp = part(name, limit);
    final compressed = Uint8List.sublistView(
      bytes,
      zp.offset,
      zp.offset + zp.compressed,
    );
    if (_itCode(
          () => rust_it.itReadRoute(method: zp.method),
          () => zp.method == 0 ? 0 : 1,
        ) ==
        0) {
      if (_itBool(
        () => rust_it.itCrcMismatch(crcEq: getCrc32(compressed) == zp.crc),
        () => getCrc32(compressed) != zp.crc,
      )) {
        throw const FormatException('ZIP checksum mismatch.');
      }
      return compressed;
    }
    final sink = _Inflated(zp.size);
    final decoder = ZLibDecoder(raw: true).startChunkedConversion(sink);
    // Limit both native input per add and actual output retained, not just
    // declared sizes. Never retry/close after a budget exception from add.
    for (var i = 0; i < compressed.length; i += 1024) {
      decoder.add(
        Uint8List.sublistView(
          compressed,
          i,
          (i + 1024).clamp(0, compressed.length),
        ),
      );
    }
    decoder.close();
    final result = sink.bytes.takeBytes();
    if (_itBool(
      () => rust_it.itInflatedInvalid(
        len: result.length,
        size: zp.size,
        crcEq: getCrc32(result) == zp.crc,
      ),
      () => result.length != zp.size || getCrc32(result) != zp.crc,
    )) {
      throw const FormatException('Invalid inflated theme document.');
    }
    return result;
  }
}

final class _Inflated implements Sink<List<int>> {
  _Inflated(this.limit);
  final int limit;
  final bytes = BytesBuilder(copy: false);
  @override
  void add(List<int> chunk) {
    if (_itBool(
      () => rust_it.itInflateExceeds(
        chunk: chunk.length,
        limit: limit,
        have: bytes.length,
      ),
      () => chunk.length > limit - bytes.length,
    )) {
      throw const FormatException('Inflated data exceeds size limit.');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}

/// A confirmed, immutable local library. A null selection uses built-in themes.
@immutable
final class ImportedThemeLibrary {
  ImportedThemeLibrary._(Iterable<ImportedTheme> entries, this.selectedId)
    : themes = List.unmodifiable(entries);
  final List<ImportedTheme> themes;
  final String? selectedId;
  ImportedTheme? get selected =>
      themes.where((t) => t.id == selectedId).firstOrNull;
}

/// Device-local, single-key transactions. Saving a variant is idempotent;
/// removing the active variant also clears the selection in the same write.
/// No source bytes, archive paths, script references, or tokenColors are saved.
final class ImportedThemeStore {
  ImportedThemeStore(this._prefs);
  final SharedPreferences _prefs;
  static const preferenceKey = 'imported_vscode_themes_v1';
  static const maxSaved = 48;
  static const _maxRecordChars = 96 * 1024;
  static final _queues = Expando<_StoreQueue>();
  _StoreQueue get _queue => _queues[_prefs] ??= _StoreQueue();

  /// Returns no imports for corrupt/unknown data, without rewriting it. Reads
  /// during a save expose the previous confirmed selection, not plugin optimism.
  ImportedThemeLibrary read() {
    if (_queue.confirmed case final confirmed?) return confirmed;
    try {
      return _decodeLibrary(_prefs.get(preferenceKey));
    } on FormatException {
      return ImportedThemeLibrary._([], null);
    }
  }

  /// Save only the user-chosen variant. A matching VSIX publisher/name/path
  /// updates in place; standalone IDs hash the normalised label and palette.
  Future<void> save(ImportedTheme theme, {bool select = true}) =>
      _change((old) {
        final items = {for (final t in old.themes) t.id: t, theme.id: theme};
        if (_itBool(
          () => rust_it.itLibraryFull(len: items.length),
          () => items.length > maxSaved,
        )) {
          throw StateError('Theme library is full.');
        }
        return ImportedThemeLibrary._(
          items.values,
          select ? theme.id : old.selectedId,
        );
      });

  /// Select an existing variant or pass null to return to built-in themes.
  Future<void> select(String? id) => _change((old) {
    if (_itBool(
      () => rust_it.itSelectUnknown(
        present: id != null,
        known: old.themes.any((t) => t.id == id),
      ),
      () => id != null && !old.themes.any((t) => t.id == id),
    )) {
      throw StateError('Unknown imported theme.');
    }
    return ImportedThemeLibrary._(old.themes, id);
  });

  /// Idempotent. Removing an unselected import preserves the active one.
  Future<void> remove(String id) => _change(
    (old) => ImportedThemeLibrary._(
      old.themes.where((t) => t.id != id),
      _itBool(
            () => rust_it.itRemoveSelected(isSelected: old.selectedId == id),
            () => old.selectedId == id,
          )
          ? null
          : old.selectedId,
    ),
  );

  Future<void> _change(
    ImportedThemeLibrary Function(ImportedThemeLibrary) change,
  ) => _queue.enqueue(() async {
    final previous = _prefs.get(preferenceKey);
    final old = _decodeLibrary(
      previous,
    ); // Don't overwrite corrupt/future data.
    final next = change(old);
    final encoded = next.themes.isEmpty
        ? null
        : jsonEncode({
            'version': 1,
            'selected': next.selectedId,
            'themes': [for (final t in next.themes) t._record()],
          });
    if (previous == encoded) return;
    _queue.confirmed = old;
    try {
      if (!await _set(encoded)) {
        throw StateError('Could not save imported theme.');
      }
    } catch (_) {
      // Legacy SharedPreferences mutates the cached value before platform I/O.
      try {
        await _set(previous as String?);
      } catch (_) {
        /* Preserve original failure. */
      }
      rethrow;
    } finally {
      _queue.confirmed = null;
    }
  });

  Future<bool> _set(String? value) => value == null
      ? _prefs.remove(preferenceKey)
      : _prefs.setString(preferenceKey, value);

  static ImportedThemeLibrary _decodeLibrary(Object? record) {
    if (record == null) return ImportedThemeLibrary._([], null);
    const invalid = FormatException('Invalid saved theme library.');
    if (_itBool(
      () => rust_it.itRecordInvalid(
        isString: record is String,
        len: record is String ? record.length : 0,
      ),
      () => record is! String || record.length > _maxRecordChars,
    )) {
      throw invalid;
    }
    final obj = _decodeObject(record as String);
    final list = obj['themes'];
    if (_itBool(
      () => rust_it.itLibraryInvalid(
        versionOk: obj['version'] == 1,
        isList: list is List,
        len: list is List ? list.length : 0,
      ),
      () => obj['version'] != 1 || list is! List || list.length > maxSaved,
    )) {
      throw invalid;
    }
    final ids = <String>{}, items = <ImportedTheme>[];
    for (final entry in list as List) {
      if (entry is! Map) throw invalid;
      final id = entry['id'],
          source = _text(entry['source']),
          label = _text(entry['label']);
      final colors = entry['colors'];
      final idAdded = id is String && ids.add(id);
      if (_itBool(
        () => rust_it.itEntryRecordInvalid(
          idString: id is String,
          idMatched: id is String && RegExp(r'^vsc-[0-9a-f]{64}$').hasMatch(id),
          added: idAdded,
          sourceNull: source == null,
          labelNull: label == null,
          colorsMap: colors is Map,
        ),
        () =>
            id is! String ||
            !RegExp(r'^vsc-[0-9a-f]{64}$').hasMatch(id) ||
            !idAdded ||
            source == null ||
            label == null ||
            colors is! Map,
      )) {
        throw invalid;
      }
      final brightness = switch (_itCode(
        () => rust_it.itBrightnessCode(
          dark: entry['brightness'] == 'dark',
          light: entry['brightness'] == 'light',
        ),
        () => entry['brightness'] == 'dark'
            ? 0
            : (entry['brightness'] == 'light' ? 1 : 2),
      )) {
        0 => Brightness.dark,
        1 => Brightness.light,
        _ => throw invalid,
      };
      final palette = <ImportedThemeColor, Color>{};
      for (final r in ImportedThemeColor.values) {
        final n = (colors as Map)[r.name];
        if (_itBool(
          () =>
              rust_it.itColorInvalid(isInt: n is int, value: n is int ? n : 0),
          () => n is! int || n < 0xff000000 || n > 0xffffffff,
        )) {
          throw invalid;
        }
        palette[r] = _imported(n as int);
      }
      items.add(
        ImportedTheme._(id as String, label!, source!, brightness, palette),
      );
    }
    final selected = obj['selected'];
    if (_itBool(
      () => rust_it.itSelectedInvalid(
        present: selected != null,
        isString: selected is String,
        known: selected is String && ids.contains(selected),
      ),
      () =>
          selected != null && (selected is! String || !ids.contains(selected)),
    )) {
      throw invalid;
    }
    return ImportedThemeLibrary._(items, selected as String?);
  }
}

final class _StoreQueue {
  Future<void>? _tail;
  ImportedThemeLibrary? confirmed;
  Future<void> enqueue(Future<void> Function() operation) {
    final result = (_tail ?? Future<void>.value()).then((_) => operation());
    final settled = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _tail = settled;
    settled.then((_) {
      if (identical(_tail, settled)) _tail = null;
    });
    return result;
  }
}
