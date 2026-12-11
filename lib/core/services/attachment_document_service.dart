import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart'
    show compute, immutable, visibleForTesting;
import 'package:xml/xml.dart' show XmlDefaultEntityMapping;
import 'package:xml/xml_events.dart';

import '../../src/rust/api/attachment_document.dart' as rust_ad;
import '../../src/rust/frb_generated.dart' show RustLib;

int _adCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

bool _adocNativeFailed = false;
void _adocNoteFailure(Object error) {
  if (_adocNativeFailed) return;
  _adocNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _adocNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _adocNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
/// The latch is per isolate: the preview worker falls back to the Dart
/// original instead of re-initializing the native library repeatedly, and a
/// native failure there never becomes a preview error by itself.
int _adocPlan(Object Function() call, int Function() fallback, int max) {
  if (_adocNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _adocNoteFailure(e);
    return fallback();
  }
}

/// Only the ZIP/XML Office formats are supported, not legacy binary or macro
/// enabled documents. The preview never follows links or evaluates formulas.
bool attachmentIsDocument(String extension) =>
    const {'docx', 'xlsx', 'pptx'}.contains(extension.toLowerCase());

@immutable
class AttachmentDocumentLimits {
  const AttachmentDocumentLimits({
    this.maxCompressedBytes = 25 * 1024 * 1024,
    this.maxEntries = 1024,
    this.maxEntryBytes = 4 * 1024 * 1024,
    this.maxInflatedBytes = 16 * 1024 * 1024,
    this.maxTextCharacters = 64 * 1024,
    this.maxXmlEvents = 200000,
    this.maxXmlDepth = 64,
    this.maxSharedStrings = 20000,
    this.maxSections = 256,
  });

  final int maxCompressedBytes;
  final int maxEntries;
  final int maxEntryBytes;
  final int maxInflatedBytes;
  final int maxTextCharacters;
  final int maxXmlEvents;
  final int maxXmlDepth;
  final int maxSharedStrings;
  final int maxSections;

  bool get _valid =>
      maxCompressedBytes > 0 &&
      maxEntries > 0 &&
      maxEntryBytes > 0 &&
      maxInflatedBytes > 0 &&
      maxTextCharacters > 0 &&
      maxXmlEvents > 0 &&
      maxXmlDepth > 0 &&
      maxSharedStrings > 0 &&
      maxSections > 0;
}

@immutable
class AttachmentDocumentPreviewData {
  const AttachmentDocumentPreviewData({
    this.text = '',
    this.truncated = false,
    this.failed = false,
  });

  const AttachmentDocumentPreviewData.failed()
    : text = '',
      truncated = false,
      failed = true;

  final String text;
  final bool truncated;
  final bool failed;
  bool get isEmpty => !failed && text.trim().isEmpty;
}

/// No filesystem, network, external viewer, WebView, or active-content reads.
/// Each native preview parses in a worker isolate and returns only inert text.
class AttachmentDocumentService {
  static Future<AttachmentDocumentPreviewData> preview(
    Uint8List bytes,
    String extension, {
    AttachmentDocumentLimits limits = const AttachmentDocumentLimits(),
  }) async {
    // Main-isolate pre-flight only; the worker parser keeps Dart validation.
    final lower = extension.toLowerCase();
    final plan = _adCode(
      () => rust_ad.adInputPlan(
        isDocx: lower == 'docx',
        isXlsx: lower == 'xlsx',
        isPptx: lower == 'pptx',
        byteCount: bytes.length,
        maxCompressedBytes: limits.maxCompressedBytes,
        maxEntries: limits.maxEntries,
        maxEntryBytes: limits.maxEntryBytes,
        maxInflatedBytes: limits.maxInflatedBytes,
        maxTextCharacters: limits.maxTextCharacters,
        maxXmlEvents: limits.maxXmlEvents,
        maxXmlDepth: limits.maxXmlDepth,
        maxSharedStrings: limits.maxSharedStrings,
        maxSections: limits.maxSections,
      ),
      () => _validInput(bytes, extension, limits) ? 1 : 0,
    );
    if (plan != 1) {
      return const AttachmentDocumentPreviewData.failed();
    }
    // Snapshot before the async boundary. Neither caller mutations nor worker
    // mutations can change the input associated with a displayed preview.
    final request = _DocumentRequest(
      Uint8List.fromList(bytes).asUnmodifiableView(),
      extension.toLowerCase(),
      limits,
    );
    try {
      return await compute(
        _parseDocument,
        request,
        debugLabel: 'office-preview',
      );
    } catch (_) {
      return const AttachmentDocumentPreviewData.failed();
    }
  }

  /// Synchronous seam for malicious-container/budget tests. UI code uses
  /// [preview], never this method, so decompression/XML stay off its isolate.
  @visibleForTesting
  static AttachmentDocumentPreviewData parse(
    Uint8List bytes,
    String extension, {
    AttachmentDocumentLimits limits = const AttachmentDocumentLimits(),
  }) =>
      _parseDocument(_DocumentRequest(bytes, extension.toLowerCase(), limits));
}

bool _validInput(
  Uint8List bytes,
  String extension,
  AttachmentDocumentLimits limits,
) =>
    limits._valid &&
    attachmentIsDocument(extension) &&
    bytes.isNotEmpty &&
    bytes.length <= limits.maxCompressedBytes;

@immutable
class _DocumentRequest {
  const _DocumentRequest(this.bytes, this.extension, this.limits);
  final Uint8List bytes;
  final String extension;
  final AttachmentDocumentLimits limits;
}

AttachmentDocumentPreviewData _parseDocument(_DocumentRequest request) {
  final output = _LimitedText(request.limits.maxTextCharacters);
  try {
    if (!_validInput(request.bytes, request.extension, request.limits)) {
      return const AttachmentDocumentPreviewData.failed();
    }
    final package = _OfficePackage(request.bytes, request.limits);
    switch (request.extension) {
      case 'docx':
        _readWord(package, output);
      case 'xlsx':
        _readWorkbook(package, output);
      case 'pptx':
        _readPresentation(package, output);
    }
    return AttachmentDocumentPreviewData(text: output.text);
  } on _TextLimitReached {
    return AttachmentDocumentPreviewData(text: output.text, truncated: true);
  } catch (_) {
    // No parser details or untrusted XML are exposed to the user on failure.
    return const AttachmentDocumentPreviewData.failed();
  }
}

class _TextLimitReached implements Exception {
  const _TextLimitReached();
}

class _LimitedText {
  _LimitedText(this.limit);
  final int limit;
  final _buffer = StringBuffer();
  String get text => _buffer.toString();

  void add(String value) {
    final remaining = limit - _buffer.length;
    // Do not split an emoji/non-BMP character at the preview boundary.
    final surrogateAtBoundary =
        value.length > remaining &&
        remaining > 0 &&
        value.codeUnitAt(remaining - 1) >= 0xd800 &&
        value.codeUnitAt(remaining - 1) <= 0xdbff;
    final plan = _adocPlan(
      () => rust_ad.adocLimitedAdd(
        valueLen: value.length,
        remaining: remaining,
        surrogateAtBoundary: surrogateAtBoundary,
      ),
      () => value.length <= remaining
          ? 0
          : surrogateAtBoundary
          ? 2
          : 1,
      2,
    );
    if (plan == 0) {
      _buffer.write(value);
      return;
    }
    _buffer.write(value.substring(0, plan == 2 ? remaining - 1 : remaining));
    throw const _TextLimitReached();
  }
}

const _wordNamespaces = {
  'http://schemas.openxmlformats.org/wordprocessingml/2006/main',
  'http://purl.oclc.org/ooxml/wordprocessingml/main',
};
const _sheetNamespaces = {
  'http://schemas.openxmlformats.org/spreadsheetml/2006/main',
  'http://purl.oclc.org/ooxml/spreadsheetml/main',
};
const _presentationNamespaces = {
  'http://schemas.openxmlformats.org/presentationml/2006/main',
  'http://purl.oclc.org/ooxml/presentationml/main',
};
const _drawingNamespaces = {
  'http://schemas.openxmlformats.org/drawingml/2006/main',
  'http://purl.oclc.org/ooxml/drawingml/main',
};
const _officeRelationshipNamespaces = {
  'http://schemas.openxmlformats.org/officeDocument/2006/relationships',
  'http://purl.oclc.org/ooxml/officeDocument/relationships',
};
const _packageRelationshipNamespaces = {
  'http://schemas.openxmlformats.org/package/2006/relationships',
  'http://purl.oclc.org/ooxml/package/relationships',
};

bool _is(XmlStartElementEvent element, Set<String> namespaces, String name) =>
    element.localName == name && namespaces.contains(element.namespaceUri);

String? _attribute(XmlStartElementEvent element, String name) {
  for (final attribute in element.attributes) {
    if (attribute.name == name) return attribute.value;
  }
  return null;
}

String _relationshipId(XmlStartElementEvent element) {
  for (final attribute in element.attributes) {
    if (attribute.localName == 'id' &&
        _officeRelationshipNamespaces.contains(attribute.namespaceUri)) {
      return attribute.value;
    }
  }
  throw const FormatException('Missing relationship');
}

bool _hasAncestor(
  XmlStartElementEvent element,
  Set<String> namespaces,
  String name,
) {
  for (var parent = element.parent; parent != null; parent = parent.parent) {
    if (_is(parent, namespaces, name)) return true;
  }
  return false;
}

void _readWord(_OfficePackage package, _LimitedText output) {
  final rowCells = <int>[];
  var cellParagraphs = 0;
  package.walk(
    'word/document.xml',
    _wordNamespaces,
    'document',
    onStart: (element) {
      final isTr = _is(element, _wordNamespaces, 'tr');
      final isTc = _is(element, _wordNamespaces, 'tc');
      final rowCellsNonempty = isTc && rowCells.isNotEmpty;
      final lastCellPositive = isTc && rowCellsNonempty && rowCells.last > 0;
      final isPInTc =
          _is(element, _wordNamespaces, 'p') &&
          _hasAncestor(element, _wordNamespaces, 'tc');
      // Post-increment exactly once at the original point; the fallback
      // reads this local and never repeats it.
      final paraIndex = isPInTc ? cellParagraphs++ : 0;
      final inRun = _hasAncestor(element, _wordNamespaces, 'r');
      final inRunTab = inRun && _is(element, _wordNamespaces, 'tab');
      final inRunBreak =
          inRun &&
          (_is(element, _wordNamespaces, 'br') ||
              _is(element, _wordNamespaces, 'cr'));
      final mask = _adocPlan(
        () => rust_ad.adocWordStart(
          isTr: isTr,
          isTc: isTc,
          rowCellsNonempty: rowCellsNonempty,
          lastCellPositive: lastCellPositive,
          isPInTc: isPInTc,
          cellParaPositive: isPInTc && paraIndex > 0,
          inRunTab: inRunTab,
          inRunBreak: inRunBreak,
        ),
        () =>
            (isTr ? 1 : 0) |
            (isTc && rowCellsNonempty && lastCellPositive ? 2 : 0) |
            (isTc ? 4 : 0) |
            (isPInTc && paraIndex > 0 ? 8 : 0) |
            (inRunTab ? 16 : 0) |
            (inRunBreak ? 32 : 0),
        63,
      );
      if (mask & 1 != 0) rowCells.add(0);
      if (mask & 2 != 0) output.add('\t');
      if (mask & 4 != 0) {
        if (rowCellsNonempty) rowCells[rowCells.length - 1]++;
        cellParagraphs = 0;
      }
      if (mask & 8 != 0) output.add('\n');
      if (mask & 16 != 0) output.add('\t');
      if (mask & 32 != 0) output.add('\n');
    },
    onText: (text, parent) {
      if (parent != null && _is(parent, _wordNamespaces, 't')) output.add(text);
    },
    onEnd: (element) {
      if (_is(element, _wordNamespaces, 'p') &&
          !_hasAncestor(element, _wordNamespaces, 'tc')) {
        output.add('\n');
      }
      if (_is(element, _wordNamespaces, 'tr')) {
        output.add('\n');
        rowCells.removeLast();
      }
    },
  );
}

class _Relationship {
  const _Relationship(this.type, this.part);
  final String type;
  final String part;
  bool isType(String name) => _officeRelationshipNamespaces.any(
    (namespace) => type == '$namespace/$name',
  );
}

Map<String, _Relationship> _relationships(
  _OfficePackage package,
  String source,
) {
  final slash = source.lastIndexOf('/');
  final path =
      '${source.substring(0, slash + 1)}_rels/${source.substring(slash + 1)}.rels';
  final result = <String, _Relationship>{};
  final ids = <String>{};
  package.walk(
    path,
    _packageRelationshipNamespaces,
    'Relationships',
    onStart: (element) {
      final isRelationship = _is(
        element,
        _packageRelationshipNamespaces,
        'Relationship',
      );
      String? id;
      String? type;
      String? target;
      var idOk = false;
      if (isRelationship) {
        id = _attribute(element, 'Id');
        type = _attribute(element, 'Type');
        target = _attribute(element, 'Target');
        // ids.add exactly once; the fallback reads idOk, never re-adds.
        idOk = id != null && id.isNotEmpty && ids.add(id);
      }
      final typeNonnull = isRelationship && idOk && type != null;
      final targetNonnull = isRelationship && idOk && target != null;
      final valid = isRelationship && idOk && typeNonnull && targetNonnull;
      final mode = valid ? _attribute(element, 'TargetMode') : null;
      final modeCode = !valid
          ? 0
          : mode == null
          ? 0
          : mode == 'External'
          ? 1
          : mode == 'Internal'
          ? 2
          : 3;
      var typeClass = 2;
      _Relationship? relationship;
      if (valid && (modeCode == 0 || modeCode == 2)) {
        relationship = _Relationship(type, '');
        if (relationship.isType('chartsheet') ||
            relationship.isType('dialogsheet') ||
            relationship.isType('macrosheet') ||
            relationship.isType('intlMacrosheet')) {
          typeClass = 0;
        } else if (relationship.isType('worksheet') ||
            relationship.isType('sharedStrings') ||
            relationship.isType('slide')) {
          typeClass = 1;
        }
      }
      final plan = _adocPlan(
        () => rust_ad.adocRelationshipEntry(
          isRelationship: isRelationship,
          idOk: idOk,
          typeNonnull: typeNonnull,
          targetNonnull: targetNonnull,
          modeCode: modeCode,
          typeClass: typeClass,
        ),
        () => !isRelationship
            ? 0
            : !valid
            ? 1
            : modeCode == 1
            ? 2
            : modeCode == 3
            ? 3
            : typeClass == 0
            ? 4
            : typeClass == 1
            ? 5
            : 6,
        6,
      );
      if (plan == 1) {
        throw const FormatException('Invalid relationship');
      }
      // External hyperlinks, images, etc. are never read, resolved or fetched.
      if (plan == 3) {
        throw const FormatException('Invalid relationship mode');
      }
      if (plan == 4) {
        // Retain the type without resolving or reading unsupported sheet data.
        result[id!] = relationship!;
      } else if (plan == 5) {
        result[id!] = _Relationship(type!, _resolvePart(source, target!));
      }
    },
  );
  return result;
}

String _resolvePart(String source, String target) {
  final uri = Uri.parse(target);
  final hasScheme = uri.hasScheme;
  final hasAuthority = !hasScheme && uri.hasAuthority;
  final hasQuery = !hasScheme && !hasAuthority && uri.hasQuery;
  final hasFragment =
      !hasScheme && !hasAuthority && !hasQuery && uri.hasFragment;
  final hasBackslash =
      !hasScheme &&
      !hasAuthority &&
      !hasQuery &&
      !hasFragment &&
      target.contains('\\');
  final anyBad =
      hasScheme || hasAuthority || hasQuery || hasFragment || hasBackslash;
  final absolute = !anyBad && target.startsWith('/');
  final route = _adocPlan(
    () => rust_ad.adocResolvePart(
      hasScheme: hasScheme,
      hasAuthority: hasAuthority,
      hasQuery: hasQuery,
      hasFragment: hasFragment,
      hasBackslash: hasBackslash,
      absolute: absolute,
    ),
    () => anyBad
        ? 0
        : absolute
        ? 2
        : 1,
    2,
  );
  if (route == 0) {
    throw const FormatException('Not an internal part');
  }
  final segments = route == 2 ? <String>[] : (source.split('/')..removeLast());
  for (final segment in uri.pathSegments) {
    final segmentCode = segment.isEmpty || segment == '.'
        ? 0
        : segment == '..'
        ? 1
        : 2;
    final segmentsEmpty = segmentCode == 1 && segments.isEmpty;
    final segmentBad =
        segmentCode == 2 &&
        (segment.contains('/') ||
            segment.contains('\\') ||
            segment.contains(':') ||
            segment.codeUnits.any((unit) => unit < 32 || unit == 127));
    final plan = _adocPlan(
      () => rust_ad.adocPartSegment(
        segmentCode: segmentCode,
        segmentsEmpty: segmentsEmpty,
        segmentBad: segmentBad,
      ),
      () => segmentCode == 0
          ? 0
          : segmentCode == 1
          ? (segmentsEmpty ? 1 : 2)
          : segmentBad
          ? 3
          : 4,
      4,
    );
    if (plan == 1) throw const FormatException('Part escapes package');
    if (plan == 2) segments.removeLast();
    if (plan == 3) throw const FormatException('Invalid part name');
    if (plan == 4) segments.add(segment);
  }
  return segments.join('/');
}

String _relatedPart(
  Map<String, _Relationship> relationships,
  String id,
  String type,
  String prefix,
) {
  final relationship = relationships[id];
  if (relationship == null ||
      !relationship.isType(type) ||
      !relationship.part.startsWith(prefix) ||
      !relationship.part.endsWith('.xml')) {
    throw const FormatException('Missing internal document part');
  }
  return relationship.part;
}

void _readWorkbook(_OfficePackage package, _LimitedText output) {
  final relationships = _relationships(package, 'xl/workbook.xml');
  final sheets = <({String name, String id})>[];
  package.walk(
    'xl/workbook.xml',
    _sheetNamespaces,
    'workbook',
    onStart: (element) {
      final isSheet = _is(element, _sheetNamespaces, 'sheet');
      final name = isSheet && sheets.length < package.limits.maxSections
          ? _attribute(element, 'name')
          : null;
      final nameNonnull =
          isSheet && sheets.length < package.limits.maxSections && name != null;
      final plan = _adocPlan(
        () => rust_ad.adocWorkbookSheet(
          isSheet: isSheet,
          sheetsLen: sheets.length,
          maxSections: package.limits.maxSections,
          nameNonnull: nameNonnull,
        ),
        () => !isSheet
            ? 0
            : sheets.length >= package.limits.maxSections
            ? 1
            : !nameNonnull
            ? 2
            : 3,
        3,
      );
      if (plan == 1) {
        throw const FormatException('Too many sheets');
      }
      if (plan == 2) throw const FormatException('Missing sheet name');
      if (plan == 3) {
        sheets.add((name: name!, id: _relationshipId(element)));
      }
    },
  );
  final sharedParts = relationships.values
      .where((relationship) => relationship.isType('sharedStrings'))
      .toList();
  if (sharedParts.length > 1) {
    throw const FormatException('Ambiguous shared strings');
  }
  final shared = sharedParts.isEmpty
      ? const <String>[]
      : _readSharedStrings(package, sharedParts.single.part);
  final seen = <String>{};
  for (final sheet in sheets) {
    final relationship = relationships[sheet.id];
    final hasRel = relationship != null;
    final unsupportedType =
        hasRel &&
        (relationship.isType('chartsheet') ||
            relationship.isType('dialogsheet') ||
            relationship.isType('macrosheet') ||
            relationship.isType('intlMacrosheet'));
    String? path;
    var seenAdded = false;
    if (!unsupportedType) {
      path = _relatedPart(
        relationships,
        sheet.id,
        'worksheet',
        'xl/worksheets/',
      );
      // seen.add exactly once; the fallback reads seenAdded.
      seenAdded = seen.add(path);
    }
    final plan = _adocPlan(
      () => rust_ad.adocSheetRoute(
        hasRel: hasRel,
        unsupportedType: unsupportedType,
        seenAdded: seenAdded,
      ),
      () => unsupportedType
          ? 0
          : seenAdded
          ? 2
          : 1,
      2,
    );
    if (plan == 0) continue;
    if (plan == 1) throw const FormatException('Duplicate sheet');
    _readSheet(package, path!, sheet.name, shared, output);
  }
}

List<String> _readSharedStrings(_OfficePackage package, String path) {
  if (!path.startsWith('xl/') || !path.endsWith('.xml')) {
    throw const FormatException('Invalid shared strings part');
  }
  final result = <String>[];
  StringBuffer? current;
  package.walk(
    path,
    _sheetNamespaces,
    'sst',
    onStart: (element) {
      if (_is(element, _sheetNamespaces, 'si')) {
        if (current != null ||
            result.length >= package.limits.maxSharedStrings) {
          throw const FormatException('Too many shared strings');
        }
        current = StringBuffer();
      }
    },
    onText: (text, parent) {
      if (parent != null &&
          _is(parent, _sheetNamespaces, 't') &&
          !_hasAncestor(parent, _sheetNamespaces, 'rPh')) {
        current?.write(text);
      }
    },
    onEnd: (element) {
      if (_is(element, _sheetNamespaces, 'si')) {
        result.add(current!.toString());
        current = null;
      }
    },
  );
  return result;
}

class _Cell {
  _Cell(this.coordinate, this.type);
  final String coordinate;
  final String? type;
  final value = StringBuffer();
  final inline = StringBuffer();

  String text(List<String> shared) {
    final typeCode = type == 'inlineStr'
        ? 0
        : type == 's'
        ? 1
        : 2;
    final raw = typeCode == 0 ? '' : value.toString();
    final index = typeCode == 1 ? int.tryParse(raw.trim()) : null;
    final indexValid =
        typeCode == 1 && index != null && index >= 0 && index < shared.length;
    final plan = _adocPlan(
      () => rust_ad.adocCellText(typeCode: typeCode, indexValid: indexValid),
      () => typeCode == 0
          ? 0
          : typeCode == 1
          ? (indexValid ? 1 : 3)
          : 2,
      3,
    );
    if (plan == 0) return inline.toString();
    if (plan == 2) return raw;
    if (plan == 3) {
      throw const FormatException('Invalid shared string index');
    }
    return shared[index!];
  }
}

void _readSheet(
  _OfficePackage package,
  String path,
  String name,
  List<String> shared,
  _LimitedText output,
) {
  var row = 0;
  var column = 0;
  var inRow = false;
  var titled = false;
  _Cell? cell;
  package.walk(
    path,
    _sheetNamespaces,
    'worksheet',
    onStart: (element) {
      final isRow = _is(element, _sheetNamespaces, 'row');
      int? number;
      if (isRow && !inRow) {
        final next = _attribute(element, 'r');
        number = next == null ? row + 1 : int.tryParse(next);
      }
      final numberValid =
          isRow &&
          !inRow &&
          number != null &&
          number > row &&
          number <= 1048576;
      final rowPlan = _adocPlan(
        () => rust_ad.adocSheetRow(
          isRow: isRow,
          inRow: isRow && inRow,
          numberValid: numberValid,
        ),
        () => !isRow
            ? 0
            : inRow
            ? 1
            : !numberValid
            ? 2
            : 3,
        3,
      );
      if (rowPlan == 1) throw const FormatException('Nested row');
      if (rowPlan == 2) {
        throw const FormatException('Invalid row coordinate');
      }
      if (rowPlan == 3) {
        row = number!;
        column = 0;
        inRow = true;
      }
      final isC = _is(element, _sheetNamespaces, 'c');
      String? coordinate;
      int? nextColumn;
      if (isC && inRow && cell == null) {
        coordinate = _attribute(element, 'r');
        nextColumn = coordinate == null ? column + 1 : _column(coordinate, row);
      }
      final nextValid =
          isC &&
          inRow &&
          cell == null &&
          nextColumn != null &&
          nextColumn > column &&
          nextColumn <= 16384;
      final cellPlan = _adocPlan(
        () => rust_ad.adocSheetCell(
          isC: isC,
          inRow: isC && inRow,
          hasCell: isC && cell != null,
          nextValid: nextValid,
        ),
        () => !isC
            ? 0
            : (!inRow || cell != null)
            ? 1
            : !nextValid
            ? 2
            : 3,
        3,
      );
      if (cellPlan == 1) {
        throw const FormatException('Cell outside row');
      }
      if (cellPlan == 2) {
        throw const FormatException('Invalid cell coordinate');
      }
      if (cellPlan == 3) {
        column = nextColumn!;
        cell = _Cell(
          coordinate ?? '${_columnName(column)}$row',
          _attribute(element, 't'),
        );
      }
    },
    onText: (text, parent) {
      if (parent == null || cell == null) return;
      if (_is(parent, _sheetNamespaces, 'v')) cell!.value.write(text);
      if (_is(parent, _sheetNamespaces, 't') &&
          _hasAncestor(parent, _sheetNamespaces, 'is') &&
          !_hasAncestor(parent, _sheetNamespaces, 'rPh')) {
        cell!.inline.write(text);
      }
    },
    onEnd: (element) {
      if (_is(element, _sheetNamespaces, 'c')) {
        if (!titled) {
          if (output.text.isNotEmpty) output.add('\n');
          output.add('[$name]\n');
          titled = true;
        }
        // Sparse coordinate/value lines preserve explicit blanks and missing
        // columns/rows without expanding a hostile XFD1048576-sized grid.
        output.add('${cell!.coordinate}\t');
        output.add(cell!.text(shared));
        output.add('\n');
        cell = null;
      }
      if (_is(element, _sheetNamespaces, 'row')) inRow = false;
    },
  );
}

int _column(String coordinate, int row) {
  final match = RegExp(
    r'^([A-Z]{1,3})([1-9][0-9]{0,6})$',
  ).firstMatch(coordinate);
  if (match == null || int.tryParse(match[2]!) != row) {
    throw const FormatException('Invalid cell coordinate');
  }
  var result = 0;
  for (final unit in match[1]!.codeUnits) {
    result = result * 26 + unit - 64;
  }
  return result;
}

String _columnName(int column) {
  var result = '';
  while (column > 0) {
    column--;
    result = String.fromCharCode(65 + column % 26) + result;
    column ~/= 26;
  }
  return result;
}

void _readPresentation(_OfficePackage package, _LimitedText output) {
  final relationships = _relationships(package, 'ppt/presentation.xml');
  final ids = <String>[];
  package.walk(
    'ppt/presentation.xml',
    _presentationNamespaces,
    'presentation',
    onStart: (element) {
      if (!_is(element, _presentationNamespaces, 'sldId')) return;
      if (ids.length >= package.limits.maxSections) {
        throw const FormatException('Too many slides');
      }
      ids.add(_relationshipId(element));
    },
  );
  final seen = <String>{};
  for (final id in ids) {
    final path = _relatedPart(relationships, id, 'slide', 'ppt/slides/');
    if (!seen.add(path)) throw const FormatException('Duplicate slide');
    if (output.text.isNotEmpty) output.add('\n');
    package.walk(
      path,
      _presentationNamespaces,
      'sld',
      onStart: (element) {
        if (_is(element, _drawingNamespaces, 'br')) output.add('\n');
        if (_is(element, _drawingNamespaces, 'tab')) output.add('\t');
      },
      onText: (text, parent) {
        if (parent != null && _is(parent, _drawingNamespaces, 't')) {
          output.add(text);
        }
      },
      onEnd: (element) {
        if (_is(element, _drawingNamespaces, 'p')) output.add('\n');
      },
    );
  }
}

const _compatibilityNamespaces = {
  'http://schemas.openxmlformats.org/markup-compatibility/2006',
};

class _OfficeAlternative {
  _OfficeAlternative(this.element);
  final XmlStartElementEvent element;
  var selected = false;
}

/// Office often stores the same textbox twice for newer and older consumers.
/// Select the first Choice whose text vocabularies we recognise, or Fallback;
/// never combine mutually exclusive branches. Skipped XML is still validated.
class _OfficeCompatibility {
  final _alternatives = <_OfficeAlternative>[];
  XmlStartElementEvent? _suppressed;
  bool get acceptsText => _suppressed == null;

  bool start(XmlStartElementEvent element) {
    final suppressed = _suppressed != null;
    final isAltContent =
        !suppressed &&
        _is(element, _compatibilityNamespaces, 'AlternateContent');
    final isBranchChild =
        !suppressed &&
        !isAltContent &&
        _alternatives.isNotEmpty &&
        identical(element.parent, _alternatives.last.element) &&
        (_is(element, _compatibilityNamespaces, 'Choice') ||
            _is(element, _compatibilityNamespaces, 'Fallback'));
    final alreadySelected = isBranchChild && _alternatives.last.selected;
    final supported =
        isBranchChild &&
        (_is(element, _compatibilityNamespaces, 'Fallback') ||
            _supportsChoice(element));
    final plan = _adocPlan(
      () => rust_ad.adocCompatStart(
        suppressed: suppressed,
        isAltContent: isAltContent,
        isBranchChild: isBranchChild,
        alreadySelected: alreadySelected,
        supported: supported,
      ),
      () => suppressed
          ? 0
          : isAltContent
          ? 1
          : isBranchChild
          ? (alreadySelected || !supported ? 2 : 3)
          : 4,
      4,
    );
    if (plan == 0 || plan == 2) {
      if (plan == 2) _suppressed = element;
      return false;
    }
    if (plan == 1) {
      _alternatives.add(_OfficeAlternative(element));
    } else if (plan == 3) {
      _alternatives.last.selected = true;
    }
    return true;
  }

  bool end(XmlStartElementEvent element) {
    final suppressed = _suppressed != null;
    final identicalSuppressed = suppressed && identical(element, _suppressed);
    final alternativesNonempty = !suppressed && _alternatives.isNotEmpty;
    final identicalLast =
        alternativesNonempty && identical(element, _alternatives.last.element);
    final mask = _adocPlan(
      () => rust_ad.adocCompatEnd(
        suppressed: suppressed,
        identicalSuppressed: identicalSuppressed,
        alternativesNonempty: alternativesNonempty,
        identicalLast: identicalLast,
      ),
      () => suppressed
          ? (identicalSuppressed ? 2 : 0)
          : 1 | (identicalLast ? 4 : 0),
      7,
    );
    if (mask & 2 != 0) _suppressed = null;
    if (mask & 4 != 0) _alternatives.removeLast();
    return mask & 1 != 0;
  }

  bool _supportsChoice(XmlStartElementEvent element) {
    final requires = _attribute(element, 'Requires')?.trim();
    if (requires == null || requires.isEmpty) return false;
    for (final prefix in requires.split(RegExp(r'\s+'))) {
      String? namespace;
      for (
        XmlStartElementEvent? parent = element;
        parent != null && namespace == null;
        parent = parent.parent
      ) {
        namespace = _attribute(parent, 'xmlns:$prefix');
      }
      if (!_wordNamespaces.contains(namespace) &&
          !_sheetNamespaces.contains(namespace) &&
          !_presentationNamespaces.contains(namespace) &&
          !_drawingNamespaces.contains(namespace) &&
          !const {
            'http://schemas.microsoft.com/office/word/2010/wordprocessingShape',
            'http://schemas.microsoft.com/office/word/2010/wordprocessingGroup',
            'urn:schemas-microsoft-com:vml',
          }.contains(namespace)) {
        return false;
      }
    }
    return true;
  }
}

class _ZipPart {
  const _ZipPart(
    this.offset,
    this.compressed,
    this.size,
    this.method,
    this.crc,
  );
  final int offset;
  final int compressed;
  final int size;
  final int method;
  final int crc;
}

/// A deliberately restricted ZIP reader: validate the entire central directory
/// and all local ranges BEFORE inflating any entry. No Archive/ZipDecoder is
/// instantiated (its symlink handling can eagerly inflate untrusted content).
class _OfficePackage {
  _OfficePackage(this.bytes, this.limits) {
    _index();
  }
  final Uint8List bytes;
  final AttachmentDocumentLimits limits;
  final _parts = <String, _ZipPart>{};
  var _inflated = 0;
  var _events = 0;

  void _index() {
    final data = ByteData.sublistView(bytes);
    void range(int start, int length, [int? end]) {
      if (start < 0 || length < 0 || start + length > (end ?? bytes.length)) {
        throw const FormatException('Invalid ZIP range');
      }
    }

    int u16(int offset) => data.getUint16(offset, Endian.little);
    int u32(int offset) => data.getUint32(offset, Endian.little);
    var end = bytes.length - 22;
    final earliest = bytes.length - 65557;
    for (; end >= 0 && end >= earliest; end--) {
      if (u32(end) == 0x06054b50 && end + 22 + u16(end + 20) == bytes.length) {
        break;
      }
    }
    if (end < 0 || end < earliest) {
      throw const FormatException('Missing ZIP directory');
    }
    final count = u16(end + 10);
    final directorySize = u32(end + 12);
    final directory = u32(end + 16);
    final nonzeroDisk = u16(end + 4) != 0 || u16(end + 6) != 0;
    final countMismatch = !nonzeroDisk && u16(end + 8) != count;
    final countBad =
        !nonzeroDisk &&
        !countMismatch &&
        (count == 0xffff || count > limits.maxEntries);
    final dirSizeSentinel =
        !nonzeroDisk &&
        !countMismatch &&
        !countBad &&
        directorySize == 0xffffffff;
    final dirSentinel =
        !nonzeroDisk &&
        !countMismatch &&
        !countBad &&
        !dirSizeSentinel &&
        directory == 0xffffffff;
    final dirEndEq =
        !nonzeroDisk &&
        !countMismatch &&
        !countBad &&
        !dirSizeSentinel &&
        !dirSentinel &&
        directory + directorySize == end;
    final directoryPlan = _adocPlan(
      () => rust_ad.adocZipDirectory(
        nonzeroDisk: nonzeroDisk,
        count: count,
        countMismatch: countMismatch,
        maxEntries: limits.maxEntries,
        dirSizeSentinel: dirSizeSentinel,
        dirSentinel: dirSentinel,
        dirEndEq: dirEndEq,
      ),
      () =>
          !nonzeroDisk &&
              !countMismatch &&
              !countBad &&
              !dirSizeSentinel &&
              !dirSentinel &&
              dirEndEq
          ? 1
          : 0,
      1,
    );
    if (directoryPlan == 0) {
      throw const FormatException('Unsupported or oversized ZIP directory');
    }
    range(directory, directorySize, end);
    var position = directory;
    var declaredTotal = 0;
    final ranges = <({int start, int end})>[];
    for (var index = 0; index < count; index++) {
      range(position, 46, end);
      if (u32(position) != 0x02014b50) {
        throw const FormatException('Invalid ZIP entry');
      }
      final flags = u16(position + 8);
      final method = u16(position + 10);
      final crc = u32(position + 16);
      final compressed = u32(position + 20);
      final size = u32(position + 24);
      final nameLength = u16(position + 28);
      final extraLength = u16(position + 30);
      final commentLength = u16(position + 32);
      final local = u32(position + 42);
      final flagsOk = flags & ~0x080e == 0;
      final methodOk = method == 0 || method == 8;
      final diskStartNonzero = flagsOk && methodOk && u16(position + 34) != 0;
      final symlink =
          flagsOk &&
          methodOk &&
          !diskStartNonzero &&
          (u32(position + 38) >> 16) & 0xf000 == 0xa000;
      final entryPlan = _adocPlan(
        () => rust_ad.adocZipEntryHeader(
          flags: flags,
          method: method,
          diskStartNonzero: diskStartNonzero,
          symlink: symlink,
          size: size,
          maxEntry: limits.maxEntryBytes,
          compressed: compressed,
          maxCompressed: limits.maxCompressedBytes,
          nameLen: nameLength,
        ),
        () =>
            flags & ~0x080e != 0 ||
                (method != 0 && method != 8) ||
                diskStartNonzero ||
                symlink ||
                size > limits.maxEntryBytes ||
                compressed > limits.maxCompressedBytes ||
                (method == 0 && compressed != size) ||
                nameLength < 1 ||
                nameLength > 1024
            ? 0
            : 1,
        1,
      );
      if (entryPlan == 0) {
        throw const FormatException('Unsupported or oversized ZIP entry');
      }
      declaredTotal += size;
      if (declaredTotal > limits.maxInflatedBytes) {
        throw const FormatException('ZIP exceeds inflation budget');
      }
      range(position + 46, nameLength + extraLength + commentLength, end);
      final nameBytes = Uint8List.sublistView(
        bytes,
        position + 46,
        position + 46 + nameLength,
      );
      final name = utf8.decode(nameBytes);
      final components = name.endsWith('/')
          ? name.substring(0, name.length - 1).split('/')
          : name.split('/');
      final nameBad =
          name.startsWith('/') ||
          name.contains('\\') ||
          name.contains(':') ||
          name.codeUnits.any((unit) => unit < 32 || unit == 127) ||
          components.any((part) => part.isEmpty || part == '.' || part == '..');
      final duplicate = !nameBad && _parts.containsKey(name);
      var localSigOk = false;
      var localFlagsEq = false;
      var localMethodEq = false;
      var localNameLenEq = false;
      if (!nameBad && !duplicate) {
        range(local, 30, directory);
        localSigOk = u32(local) == 0x04034b50;
        localFlagsEq = localSigOk && u16(local + 6) == flags;
        localMethodEq = localFlagsEq && u16(local + 8) == method;
        localNameLenEq = localMethodEq && u16(local + 26) == nameLength;
      }
      final namePlan = _adocPlan(
        () => rust_ad.adocZipNameLocal(
          nameBad: nameBad,
          duplicate: duplicate,
          localSigOk: localSigOk,
          localFlagsEq: localFlagsEq,
          localMethodEq: localMethodEq,
          localNameLenEq: localNameLenEq,
        ),
        () => nameBad || duplicate
            ? 0
            : localSigOk && localFlagsEq && localMethodEq && localNameLenEq
            ? 2
            : 1,
        2,
      );
      if (namePlan == 0) {
        throw const FormatException('Invalid or duplicate ZIP name');
      }
      if (namePlan == 1) {
        throw const FormatException('Inconsistent ZIP local header');
      }
      final content = local + 30 + nameLength + u16(local + 28);
      range(local + 30, content - local - 30, directory);
      range(content, compressed, directory);
      for (var i = 0; i < nameLength; i++) {
        if (bytes[local + 30 + i] != nameBytes[i]) {
          throw const FormatException('Inconsistent ZIP filename');
        }
      }
      final hasDataDescriptor = flags & 8 != 0;
      final crcEq = !hasDataDescriptor && u32(local + 14) == crc;
      final compressedEq =
          !hasDataDescriptor && crcEq && u32(local + 18) == compressed;
      final sizeEq =
          !hasDataDescriptor && compressedEq && u32(local + 22) == size;
      final sizesPlan = _adocPlan(
        () => rust_ad.adocZipLocalSizes(
          hasDataDescriptor: hasDataDescriptor,
          crcEq: crcEq,
          compressedEq: compressedEq,
          sizeEq: sizeEq,
        ),
        () => hasDataDescriptor || sizeEq ? 1 : 0,
        1,
      );
      if (sizesPlan == 0) {
        throw const FormatException('Inconsistent ZIP sizes');
      }
      _parts[name] = _ZipPart(content, compressed, size, method, crc);
      ranges.add((start: local, end: content + compressed));
      position += 46 + nameLength + extraLength + commentLength;
    }
    if (position != end) throw const FormatException('Invalid ZIP entry count');
    ranges.sort((a, b) => a.start.compareTo(b.start));
    for (var i = 1; i < ranges.length; i++) {
      if (ranges[i].start < ranges[i - 1].end) {
        throw const FormatException('Overlapping ZIP entries');
      }
    }
  }

  Uint8List _read(String path) {
    final part = _parts[path];
    final hasPart = part != null;
    final pathEndsSlash = path.endsWith('/');
    final readPlan = _adocPlan(
      () => rust_ad.adocReadPart(
        hasPart: hasPart,
        pathEndsSlash: pathEndsSlash,
        method: hasPart && !pathEndsSlash ? part.method : 0,
      ),
      () => !hasPart || pathEndsSlash
          ? 0
          : part.method == 0
          ? 1
          : 2,
      2,
    );
    if (readPlan == 0) {
      throw const FormatException('Missing document part');
    }
    final sink = AttachmentDocumentInflationSink(
      part!.size,
      limits.maxInflatedBytes - _inflated,
    );
    final compressed = Uint8List.sublistView(
      bytes,
      part.offset,
      part.offset + part.compressed,
    );
    if (readPlan == 1) {
      sink.add(compressed);
      sink.close();
    } else {
      // archive 4.0.9's native decodeStream buffers all output in a callback.
      // A direct chunked sink checks every emitted chunk BEFORE retaining it;
      // dishonest metadata cannot cause unbounded decompression allocation.
      final decoder = ZLibDecoder(raw: true).startChunkedConversion(sink);
      for (var offset = 0; offset < compressed.length; offset += 1024) {
        final stop = offset + 1024 < compressed.length
            ? offset + 1024
            : compressed.length;
        decoder.add(Uint8List.sublistView(compressed, offset, stop));
      }
      // Do not close/retry the decoder after an add throws a budget error: it
      // could produce more output. Its native filter is garbage collected.
      decoder.close();
    }
    final crcEq = sink.length == part.size && sink.crc == part.crc;
    final integrityPlan = _adocPlan(
      () => rust_ad.adocReadIntegrity(
        sinkLen: sink.length,
        partSize: part.size,
        crcEq: crcEq,
      ),
      () => sink.length == part.size && crcEq ? 1 : 0,
      1,
    );
    if (integrityPlan == 0) {
      throw const FormatException('ZIP integrity check failed');
    }
    _inflated += sink.length;
    return sink.takeBytes();
  }

  void walk(
    String path,
    Set<String> namespaces,
    String root, {
    void Function(XmlStartElementEvent)? onStart,
    void Function(String, XmlStartElementEvent?)? onText,
    void Function(XmlStartElementEvent)? onEnd,
  }) {
    final text = _decodeXml(_read(path));
    // Reject declarations before the XML parser even considers an internal
    // subset. Custom entities, external DTDs and stylesheet PIs are not needed.
    if (text.contains('<!DOCTYPE') || text.contains('<!ENTITY')) {
      throw const FormatException('Document declarations are not supported');
    }
    _checkXmlMarkup(text);
    final stack = <XmlStartElementEvent>[];
    final compatibility = _OfficeCompatibility();
    var rooted = false;
    for (final event in parseEvents(
      text,
      entityMapping: const _OfficeEntities(),
      validateNesting: true,
      validateDocument: true,
      withNamespace: true,
      withParent: true,
    )) {
      if (++_events > limits.maxXmlEvents) {
        throw const FormatException('XML event budget exceeded');
      }
      if (event is XmlDoctypeEvent || event is XmlProcessingEvent) {
        throw const FormatException('Active XML is not supported');
      }
      if (event is XmlStartElementEvent) {
        final attrCount = event.attributes.length;
        final attrUnique = event.attributes
            .map((attribute) => attribute.name)
            .toSet()
            .length;
        final complexityBad =
            stack.length >= limits.maxXmlDepth ||
            attrCount > 128 ||
            attrUnique != attrCount;
        final rootOk =
            !complexityBad && !rooted && _is(event, namespaces, root);
        final rootBad = !complexityBad && !rooted && !rootOk;
        // compatibility.start mutates exactly once here, after the
        // complexity/root checks; the fallback reads compatAccepts.
        final compatAccepts =
            !complexityBad && !rootBad && compatibility.start(event);
        final walkPlan = _adocPlan(
          () => rust_ad.adocWalkStart(
            stackLen: stack.length,
            maxDepth: limits.maxXmlDepth,
            attrCount: attrCount,
            attrUnique: attrUnique,
            rooted: rooted,
            rootOk: rootOk,
            compatAccepts: compatAccepts,
            selfClosing: event.isSelfClosing,
          ),
          () => complexityBad
              ? 0
              : rootBad
              ? 1
              : 2 + (compatAccepts ? 1 : 0) + (event.isSelfClosing ? 2 : 4),
          7,
        );
        if (walkPlan == 0) {
          throw const FormatException('XML complexity budget exceeded');
        }
        if (walkPlan == 1) {
          throw const FormatException('Incorrect document root');
        }
        if (!rooted) rooted = true;
        final walkMask = walkPlan - 2;
        if (walkMask & 1 != 0) onStart?.call(event);
        if (walkMask & 2 != 0) {
          if (compatibility.end(event)) onEnd?.call(event);
        } else {
          stack.add(event);
        }
      } else if (event is XmlEndElementEvent) {
        final element = stack.removeLast();
        if (compatibility.end(element)) onEnd?.call(element);
      } else if (event is XmlTextEvent) {
        final decoded = event.value;
        if (stack.isEmpty && decoded.trim().isNotEmpty) {
          throw const FormatException('Text outside document root');
        }
        if (compatibility.acceptsText) {
          onText?.call(decoded, stack.isEmpty ? null : stack.last);
        }
      } else if (event is XmlCDATAEvent) {
        if (stack.isEmpty) throw const FormatException('CDATA outside root');
        if (compatibility.acceptsText) onText?.call(event.value, stack.last);
      }
    }
    if (!rooted || stack.isNotEmpty) {
      throw const FormatException('Incomplete document XML');
    }
  }
}

/// Bound a start tag before the XML library allocates its attribute list.
/// Text/CDATA/comments remain bounded by the entry budget, not this tag cap.
void _checkXmlMarkup(String text) {
  for (final rune in text.runes) {
    if (!_xmlCharacter(rune)) {
      throw const FormatException('Invalid XML character');
    }
  }
  var start = text.indexOf('<');
  while (start >= 0) {
    String? terminator;
    if (text.startsWith('<!--', start)) terminator = '-->';
    if (text.startsWith('<![CDATA[', start)) terminator = ']]>';
    if (terminator != null) {
      final end = text.indexOf(terminator, start + 4);
      if (end < 0) throw const FormatException('Incomplete XML section');
      start = text.indexOf('<', end + terminator.length);
      continue;
    }
    var quote = 0;
    var end = start + 1;
    for (; end < text.length; end++) {
      if (end - start > 16 * 1024) {
        throw const FormatException('XML tag exceeds complexity budget');
      }
      final unit = text.codeUnitAt(end);
      if (unit == 60) throw const FormatException('Invalid XML markup');
      if (quote != 0) {
        if (unit == quote) quote = 0;
      } else if (unit == 34 || unit == 39) {
        quote = unit;
      } else if (unit == 62) {
        break;
      }
    }
    if (end == text.length) throw const FormatException('Incomplete XML tag');
    start = text.indexOf('<', end + 1);
  }
}

bool _xmlCharacter(int rune) =>
    rune == 9 ||
    rune == 10 ||
    rune == 13 ||
    (rune >= 0x20 && rune <= 0xd7ff) ||
    (rune >= 0xe000 && rune <= 0xfffd) ||
    (rune >= 0x10000 && rune <= 0x10ffff);

/// The package's default mapping tolerates unknown/bare ampersands and can
/// repeatedly search an entire text node for a missing semicolon. Restrict
/// references to built-ins/numeric characters with a linear, bounded scan.
class _OfficeEntities extends XmlDefaultEntityMapping {
  const _OfficeEntities() : super.xml();

  @override
  String decode(String input) {
    var start = input.indexOf('&');
    if (start < 0) return input;
    final output = StringBuffer(input.substring(0, start));
    while (start >= 0) {
      var end = start + 1;
      while (end < input.length &&
          end - start <= 16 &&
          input.codeUnitAt(end) != 59) {
        end++;
      }
      if (end >= input.length || end - start > 16) {
        throw const FormatException('Invalid XML reference');
      }
      output.write(decodeEntity(input.substring(start + 1, end)));
      final next = input.indexOf('&', end + 1);
      output.write(input.substring(end + 1, next < 0 ? input.length : next));
      start = next;
    }
    return output.toString();
  }

  @override
  String decodeEntity(String input) {
    final decoded = super.decodeEntity(input);
    if (decoded == null || decoded.runes.any((rune) => !_xmlCharacter(rune))) {
      throw const FormatException('Invalid XML reference');
    }
    return decoded;
  }
}

String _decodeXml(Uint8List bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0xfe && bytes[1] == 0xff))) {
    if (bytes.length.isOdd) throw const FormatException('Invalid UTF-16 XML');
    final endian = bytes[0] == 0xff ? Endian.little : Endian.big;
    final data = ByteData.sublistView(bytes);
    return String.fromCharCodes([
      for (var i = 2; i < bytes.length; i += 2) data.getUint16(i, endian),
    ]);
  }
  return utf8.decode(bytes);
}

/// Retains no bytes beyond either the declared entry size or aggregate cap.
/// The native inflater emits bounded chunks; this is not a collect-then-check
/// converter, and no allocation is based on an untrusted declared size.
@visibleForTesting
class AttachmentDocumentInflationSink implements Sink<List<int>> {
  AttachmentDocumentInflationSink(this.entryLimit, this.aggregateLimit);
  final int entryLimit;
  final int aggregateLimit;
  final _bytes = BytesBuilder(copy: false);

  /// Directly observes retention, so collect-then-check cannot pass a failure-
  /// only parser test merely because CRC/declared-size validation also fails.
  int get bufferedBytes => _bytes.length;
  var length = 0;
  var crc = 0;

  @override
  void add(List<int> data) {
    if (data.length > entryLimit - length ||
        data.length > aggregateLimit - length) {
      throw const FormatException('Inflated data exceeds budget');
    }
    length += data.length;
    crc = getCrc32(data, crc);
    _bytes.add(data);
  }

  @override
  void close() {}
  Uint8List takeBytes() => _bytes.takeBytes();
}
