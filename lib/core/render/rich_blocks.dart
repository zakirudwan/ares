import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import '../../src/rust/api/mermaid.dart' as rust_mermaid;
import '../../src/rust/api/rich_blocks.dart' as rust_rbl;
import 'artifact_library.dart';

class DiagramNode {
  const DiagramNode(this.id, this.label, this.shape);

  final String id;
  final String label;
  final String shape;
}

class DiagramEdge {
  const DiagramEdge(this.from, this.to, [this.label]);

  final String from;
  final String to;
  final String? label;
}

class DiagramModel {
  const DiagramModel({
    required this.kind,
    required this.direction,
    required this.nodes,
    required this.edges,
  });

  final String kind;
  final String direction;
  final List<DiagramNode> nodes;
  final List<DiagramEdge> edges;
}

final _nodeShape = RegExp(
  r'^([A-Za-z0-9_]+)(?:\[([^\]]+)\]|\{([^}]+)\]|\(([^)]+)\))?$',
);

DiagramNode? _node(String raw) {
  final match = _nodeShape.firstMatch(raw.trim());
  if (match == null) return null;
  final id = match.group(1)!;
  final label = match.group(2) ?? match.group(3) ?? match.group(4) ?? id;
  final shapePlan = _rblPlan(
    () => rust_rbl.rblNodeShape(
      hasRect: match.group(2) != null,
      hasDiamond: match.group(3) != null,
      hasRound: match.group(4) != null,
    ),
    2,
  );
  final shape = shapePlan == 1
      ? 'diamond'
      : shapePlan == 2
      ? 'round'
      : 'rect';
  return DiagramNode(id, label, shape);
}

/// Diagram source beyond these bounds is not drawn; it stays a code fence.
const mermaidMaxChars = 16 * 1024;
const mermaidMaxLines = 300;
const mermaidMaxLineChars = 400;

final _mermaidModels = ContentMemo<DiagramModel?>(32);

/// `from -->|label| to`, `from --> to` or `from --- to`. The first arrow
/// with whitespace on both sides wins, as the old lazy pattern chose. Each
/// arrow is checked in constant time apart from its label, and lines are
/// capped, so a long run of spaces cannot make the scan restart from every
/// character.
({String from, String to, String? label})? _mermaidLink(String line) {
  for (final arrow in const ['-->', '---']) {
    final labels = arrow == '-->';
    var at = line.indexOf(arrow);
    while (at >= 0) {
      final prevSpaceOk = at >= 2 && isMarkupSpace(line.codeUnitAt(at - 1));
      var rest = at + arrow.length;
      String? label;
      var hasLabel = false;
      if (prevSpaceOk &&
          labels &&
          rest < line.length &&
          line.codeUnitAt(rest) == 0x7c /* | */ ) {
        final close = line.indexOf('|', rest + 1);
        if (close > rest + 1) {
          label = line.substring(rest + 1, close);
          rest = close + 1;
          hasLabel = true;
        }
      }
      final restSpace =
          prevSpaceOk &&
          rest < line.length &&
          isMarkupSpace(line.codeUnitAt(rest));
      final from = restSpace ? line.substring(0, at).trimRight() : '';
      final to = restSpace ? line.substring(rest).trim() : '';
      final plan = _rblPlan(
        () => rust_rbl.rblLinkAccept(
          prevSpaceOk: prevSpaceOk,
          hasLabel: hasLabel,
          restSpace: restSpace,
          fromNonempty: restSpace && from.isNotEmpty,
          toNonempty: restSpace && to.isNotEmpty,
        ),
        1,
      );
      if (plan == 1) {
        return (from: from, to: to, label: label);
      }
      at = line.indexOf(arrow, at + 1);
    }
  }
  return null;
}

/// `from ->> to: message` (also `->`, `-->>`): the first arrow after the
/// opening word, the shortest word after it that a `:` follows, and the
/// rest. Read in one pass; the old lazy pattern
/// `^(\S+?)\s*(-{1,2}>>|->>|->)\s*(\S+?)\s*:\s*(.+)` retried every
/// split of a long arrow chain that had no message.
(String, String, String)? _sequenceMessage(String line) {
  final n = line.length;
  var tokenEnd = 0;
  while (tokenEnd < n && !isMarkupSpace(line.codeUnitAt(tokenEnd))) {
    tokenEnd++;
  }
  bool arrowAt(int at) =>
      line.startsWith('->', at) || line.startsWith('-->>', at);
  // The arrow starts inside the first word or after the spaces that end it.
  var arrow = -1;
  for (var at = line.indexOf('-', 1); at >= 0 && at < tokenEnd;) {
    if (arrowAt(at)) {
      arrow = at;
      break;
    }
    at = line.indexOf('-', at + 1);
  }
  final arrowInToken = arrow >= 0;
  var next = tokenEnd;
  if (!arrowInToken && tokenEnd > 0) {
    while (next < n && isMarkupSpace(line.codeUnitAt(next))) {
      next++;
    }
  }
  final arrowAfterSpaces =
      !arrowInToken && tokenEnd > 0 && next < n && arrowAt(next);
  final arrowPlan = _rblPlan(
    () => rust_rbl.rblSequenceArrow(
      tokenEnd: tokenEnd,
      arrowInToken: arrowInToken,
      arrowAfterSpaces: arrowAfterSpaces,
    ),
    2,
  );
  if (arrowPlan == 0) return null;
  if (arrowPlan == 2) arrow = next;
  final from = line.substring(0, arrow).trimRight();
  if (from.isEmpty) return null;
  for (final mark in const ['-->>', '->>', '->']) {
    if (!line.startsWith(mark, arrow)) continue;
    var start = arrow + mark.length;
    while (start < n && isMarkupSpace(line.codeUnitAt(start))) {
      start++;
    }
    var end = start;
    while (end < n && !isMarkupSpace(line.codeUnitAt(end))) {
      end++;
    }
    // The shortest target: the first `:` after its first character, or a
    // `:` after the spaces that end it; the message must not be empty.
    var colon = start + 1 < end ? line.indexOf(':', start + 1) : -1;
    final colonInToken = colon >= start + 1 && colon < end;
    var colonAfterSpaces = false;
    if (!colonInToken) {
      colon = end;
      while (colon < n && isMarkupSpace(line.codeUnitAt(colon))) {
        colon++;
      }
      colonAfterSpaces = colon < n && line.codeUnitAt(colon) == 0x3a /* : */;
    }
    final colonFound = colonInToken || colonAfterSpaces;
    final targetNonempty = colonFound && end > start;
    final messagePresent = targetNonempty && colon + 1 < n;
    final to = messagePresent ? line.substring(start, colon).trimRight() : '';
    final plan = _rblPlan(
      () => rust_rbl.rblSequenceMark(
        colonInToken: colonInToken,
        colonAfterSpaces: colonAfterSpaces,
        targetNonempty: targetNonempty,
        messagePresent: messagePresent,
        toNonempty: messagePresent && to.isNotEmpty,
      ),
      1,
    );
    if (plan == 0) continue;
    return (from, to, line.substring(colon + 1).trim());
  }
  return null;
}

/// A bounded flowchart or sequence diagram. Anything else stays a code fence.
/// Memoised by source, so a streaming reply re-parses only a changed diagram.
class RichBlocksPlanError implements Exception {
  RichBlocksPlanError(this.message);
  final String message;
  @override
  String toString() => 'RichBlocksPlanError: $message';
}

/// Unpaired surrogates cannot cross FFI as a Rust String; decline.
bool _hasUnpairedSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xdc00 || next > 0xdfff) return true;
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

bool _diagramEquals(DiagramModel? a, DiagramModel? b) {
  if (a == null || b == null) return a == null && b == null;
  if (a.kind != b.kind || a.direction != b.direction) return false;
  if (a.nodes.length != b.nodes.length || a.edges.length != b.edges.length) {
    return false;
  }
  for (var i = 0; i < a.nodes.length; i++) {
    final x = a.nodes[i], y = b.nodes[i];
    if (x.id != y.id || x.label != y.label || x.shape != y.shape) return false;
  }
  for (var i = 0; i < a.edges.length; i++) {
    final x = a.edges[i], y = b.edges[i];
    if (x.from != y.from || x.to != y.to || x.label != y.label) return false;
  }
  return true;
}

int _rblPlan(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw RichBlocksPlanError('rich blocks plan failed');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw RichBlocksPlanError('rich blocks plan decline/out-of-range');
  }
  return code;
}

DiagramModel? parseMermaid(String source) {
  final phase0 = _rblPlan(
    () => rust_rbl.rblMermaidPhase(
      phase: 0,
      sourceLen: source.length,
      rustEmpty: false,
      decodedIsMap: false,
    ),
    1,
  );
  if (phase0 == 0) return null;
  return _mermaidModels.lookup(source, () {
    // Longer diagrams go to the Rust port (`rust/src/api/mermaid.rs`, same
    // bounds and rules); short ones and any native-library failure stay on
    // the Dart original below.
    var rustEmpty = false;
    var decodedIsMap = false;
    DiagramModel? rustModel;
    if (source.length >= 128 && !_hasUnpairedSurrogate(source)) {
      try {
        final encoded = rust_mermaid.parseMermaid(source: source);
        rustEmpty = encoded.isEmpty;
        if (!rustEmpty) {
          final decoded = jsonDecode(encoded);
          decodedIsMap = decoded is Map;
          if (decodedIsMap) {
            final map = decoded;
            rustModel = DiagramModel(
              kind: map['kind'] as String,
              direction: map['direction'] as String,
              nodes: [
                for (final node in map['nodes'] as List)
                  DiagramNode(
                    (node as Map)['id'] as String,
                    node['label'] as String,
                    node['shape'] as String,
                  ),
              ],
              edges: [
                for (final edge in map['edges'] as List)
                  DiagramEdge(
                    (edge as Map)['from'] as String,
                    edge['to'] as String,
                    edge['label'] as String?,
                  ),
              ],
            );
          }
        }
      } on RichBlocksPlanError {
        rethrow;
      } catch (_) {
        throw RichBlocksPlanError('mermaid plan failed');
      }
      // Exact-oracle: Rust model must equal the Dart original.
      final wantModel = _parseMermaid(source);
      if (!rustEmpty && rustModel == null) {
        throw RichBlocksPlanError('mermaid plan malformed');
      }
      if (rustEmpty && wantModel != null) {
        throw RichBlocksPlanError('mermaid plan mismatch');
      }
      if (rustModel != null && !_diagramEquals(rustModel, wantModel)) {
        throw RichBlocksPlanError('mermaid plan mismatch');
      }
    }
    final phase1 = _rblPlan(
      () => rust_rbl.rblMermaidPhase(
        phase: 1,
        sourceLen: source.length,
        rustEmpty: rustEmpty,
        decodedIsMap: decodedIsMap,
      ),
      2,
    );
    if (phase1 == 1) return null;
    if (phase1 == 2) return rustModel;
    return _parseMermaid(source);
  });
}

/// Drops memoised diagrams and prose splits, for a renderer reset or a cold
/// timing test.
void resetRichBlockCaches() {
  _mermaidModels.clear();
  _prosePieces.clear();
}

DiagramModel? _parseMermaid(String source) {
  final lines = source
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('%%'))
      .toList();
  final lineCount = lines.length;
  final header = (lineCount >= 1 && lineCount <= mermaidMaxLines)
      ? lines.first.toLowerCase()
      : '';
  final headerSequence =
      lineCount >= 1 &&
      lineCount <= mermaidMaxLines &&
      header.startsWith('sequencediagram');
  final headerFlowchart =
      lineCount >= 1 &&
      lineCount <= mermaidMaxLines &&
      header.startsWith('flowchart');
  final headerGraph =
      lineCount >= 1 &&
      lineCount <= mermaidMaxLines &&
      header.startsWith('graph');
  final linesPlan = _rblPlan(
    () => rust_rbl.rblMermaidLines(
      lineCount: lineCount,
      headerSequence: headerSequence,
      headerFlowchart: headerFlowchart,
      headerGraph: headerGraph,
    ),
    3,
  );
  if (linesPlan == 0 || linesPlan == 3) return null;
  if (linesPlan == 1) {
    final nodes = <String, DiagramNode>{};
    final edges = <DiagramEdge>[];
    for (final line in lines.skip(1)) {
      if (line.length > mermaidMaxLineChars) continue;
      final message = _sequenceMessage(line);
      if (message == null) continue;
      final (from, to, label) = message;
      nodes.putIfAbsent(from, () => DiagramNode(from, from, 'actor'));
      nodes.putIfAbsent(to, () => DiagramNode(to, to, 'actor'));
      edges.add(DiagramEdge(from, to, label));
    }
    if (edges.isEmpty) return null;
    return DiagramModel(
      kind: 'sequence',
      direction: 'TD',
      nodes: nodes.values.toList(),
      edges: edges,
    );
  }
  final headerParts = header.split(RegExp(r'\s+'));
  final hasSecondToken = headerParts.length > 1;
  final directionToken = hasSecondToken ? headerParts[1].toUpperCase() : '';
  final directionPlan = _rblPlan(
    () => rust_rbl.rblDirection(
      hasSecondToken: hasSecondToken,
      isLr: hasSecondToken && directionToken == 'LR',
      isRl: hasSecondToken && directionToken == 'RL',
    ),
    2,
  );
  final direction = directionPlan == 1
      ? 'LR'
      : directionPlan == 2
      ? 'RL'
      : 'TD';
  final nodes = <String, DiagramNode>{};
  final edges = <DiagramEdge>[];
  for (final line in lines.skip(1)) {
    final link = line.length <= mermaidMaxLineChars ? _mermaidLink(line) : null;
    final linkFound = line.length <= mermaidMaxLineChars && link != null;
    final lone = line.length <= mermaidMaxLineChars && !linkFound
        ? _node(line)
        : null;
    final loneFound =
        line.length <= mermaidMaxLineChars && !linkFound && lone != null;
    final from = linkFound ? _node(link.from) : null;
    final to = linkFound ? _node(link.to) : null;
    final plan = _rblPlan(
      () => rust_rbl.rblFlowchartLine(
        lineLen: line.length,
        linkFound: linkFound,
        loneFound: loneFound,
        fromFound: linkFound && from != null,
        toFound: linkFound && to != null,
      ),
      3,
    );
    if (plan == 1) {
      nodes.putIfAbsent(lone!.id, () => lone);
    } else if (plan == 3) {
      nodes[from!.id] = from;
      nodes[to!.id] = to;
      edges.add(DiagramEdge(from.id, to.id, link!.label));
    }
  }
  if (nodes.isEmpty) return null;
  return DiagramModel(
    kind: 'flowchart',
    direction: direction,
    nodes: nodes.values.toList(),
    edges: edges,
  );
}

class SvgOp {
  const SvgOp(this.name, this.attrs);

  final String name;
  final Map<String, String> attrs;
}

class SvgDrawing {
  const SvgDrawing(this.viewBox, this.ops);

  final String viewBox;
  final List<SvgOp> ops;
}

const _svgAllowed = {
  'svg',
  'g',
  'rect',
  'circle',
  'ellipse',
  'line',
  'polyline',
  'polygon',
  'text',
  'title',
};

/// Paints a small SVG subset. Scripts, foreign objects and external URLs are
/// dropped rather than loaded.
SvgDrawing? parseSafeSvg(String source) {
  XmlDocument document;
  try {
    document = XmlDocument.parse(source);
  } on XmlException {
    return null;
  }
  final root = document.rootElement;
  if (root.name.local.toLowerCase() != 'svg') return null;
  final ops = <SvgOp>[];
  var refused = false;
  void walk(XmlElement element) {
    final name = element.name.local.toLowerCase();
    final refusedTag =
        name == 'script' ||
        name == 'foreignobject' ||
        name == 'iframe' ||
        name == 'image' ||
        name == 'use';
    var attrRefused = false;
    if (!refusedTag) {
      for (final attribute in element.attributes) {
        final key = attribute.name.local.toLowerCase();
        final value = attribute.value.trim().toLowerCase();
        if (key.startsWith('on') ||
            value.startsWith('javascript:') ||
            (key == 'href' && value.contains('://'))) {
          attrRefused = true;
          break;
        }
      }
    }
    final allowedOp =
        !refusedTag &&
        !attrRefused &&
        _svgAllowed.contains(name) &&
        name != 'svg' &&
        name != 'g';
    final plan = _rblPlan(
      () => rust_rbl.rblSvgWalk(
        refusedTag: refusedTag,
        attrRefused: attrRefused,
        allowedOp: allowedOp,
      ),
      2,
    );
    if (plan == 0) {
      refused = true;
      return;
    }
    if (plan == 1) {
      ops.add(
        SvgOp(name, {
          for (final attribute in element.attributes)
            attribute.name.local: attribute.value,
          if (name == 'text') 'text': element.innerText,
        }),
      );
    }
    for (final child in element.childElements) {
      walk(child);
    }
  }

  walk(root);
  if (refused) return null;
  return SvgDrawing(root.getAttribute('viewBox') ?? '', ops);
}

class MathPiece {
  const MathPiece(this.source, {required this.display});

  final String source;
  final bool display;
}

class AlertPiece {
  const AlertPiece(this.type, this.body);

  final String type;
  final String body;
}

class TablePiece {
  const TablePiece(this.headers, this.rows);

  final List<String> headers;
  final List<List<String>> rows;
}

class DirectivePiece {
  const DirectivePiece(this.name, this.attrs, this.raw);

  final String name;
  final Map<String, String> attrs;
  final String raw;
}

class ListingCard {
  const ListingCard({
    required this.address,
    this.price,
    this.beds,
    this.baths,
    this.size,
    this.note,
    this.facts = const [],
    this.catches = const [],
  });

  final String address;
  final String? price;
  final double? beds;
  final double? baths;
  final String? size;
  final String? note;
  final List<String> facts;
  final List<String> catches;
}

class SandboxControl {
  const SandboxControl(this.prompt, this.label);

  final String prompt;
  final String label;
}

class SandboxDocument {
  const SandboxDocument({
    required this.text,
    required this.controls,
    required this.droppedActiveContent,
  });

  final String text;
  final List<SandboxControl> controls;
  final bool droppedActiveContent;
}

const _droppedTags = {
  'script',
  'iframe',
  'object',
  'embed',
  'link',
  'meta',
  'base',
  'style',
  // Browsers never render template content; neither does the sandbox.
  'template',
};

bool _isForeign(dom.Element element) =>
    element.namespaceUri != null &&
    element.namespaceUri != 'http://www.w3.org/1999/xhtml';

/// Same active-attribute predicate the main sandbox walk strips on:
/// event handlers, javascript: URLs and remote src.
bool _hasActiveAttr(dom.Element element) {
  for (final entry in element.attributes.entries) {
    final key = entry.key.toString().toLowerCase();
    final value = entry.value.trim().toLowerCase();
    if (key.startsWith('on') ||
        value.startsWith('javascript:') ||
        (key == 'src' && value.contains('://')) ||
        (key == 'href' && value.startsWith('javascript:'))) {
      return true;
    }
  }
  return false;
}

/// One children-iterator frame. The sandbox walks push frames, never
/// individual children: stack size is then bounded by nesting depth,
/// and a parent with a million children costs one frame plus the
/// visited cap, not a million stack entries.
class _WalkFrame {
  _WalkFrame(this.children, this.depth, this.foreignAncestor);

  final List<dom.Node> children;

  /// Depth of the children in this frame.
  final int depth;
  final bool foreignAncestor;
  int index = 0;
}

/// Builds a control label by walking the control's subtree under the
/// same gates as the document walk. `element.text` must never be used
/// here: it concatenates script/style/template and foreign-content
/// text straight past the gate, so a button could display (and the
/// dropped flag would hide) exactly the content the sandbox removed.
/// Iterative with iterator frames and visited/depth budgets; anything
/// discarded or truncated inside the control reports [dropped] so the
/// removal notice still shows.
({String label, bool dropped}) _controlLabel(dom.Element root, int rootDepth) {
  const maxLabelChars = 200;
  const maxLabelVisited = 4096;
  const maxDepth = 512;
  final buf = StringBuffer();
  var dropped = false;
  var visited = 0;
  final stack = <_WalkFrame>[_WalkFrame(root.nodes, rootDepth + 1, false)];
  while (stack.isNotEmpty) {
    final frame = stack.last;
    if (frame.index >= frame.children.length) {
      stack.removeLast();
      continue;
    }
    final node = frame.children[frame.index++];
    final depth = frame.depth;
    if (++visited > maxLabelVisited) {
      dropped = true;
      break;
    }
    if (depth > maxDepth) {
      dropped = true;
      continue;
    }
    if (node is dom.Text) {
      final room = maxLabelChars - buf.length;
      if (node.text.length > room) {
        if (room > 0) buf.write(node.text.substring(0, room));
        dropped = true;
        break;
      }
      buf.write(node.text);
      continue;
    }
    if (node is! dom.Element) continue;
    final name = node.localName?.toLowerCase() ?? '';
    // Dropped tags and every foreign subtree (SVG/MathML, including
    // HTML integration points inside them) contribute no label text.
    if (_droppedTags.contains(name) || _isForeign(node)) {
      dropped = true;
      continue;
    }
    if (_hasActiveAttr(node) ||
        node.attributes.containsKey('data-hermes-send')) {
      dropped = true;
    }
    stack.add(_WalkFrame(node.nodes, depth + 1, false));
  }
  return (label: buf.toString().trim(), dropped: dropped);
}

/// Reads agent HTML as a document. No script, handler or external frame runs.
SandboxDocument? parseSandboxedHtml(String source) {
  if (!RegExp(r'<[a-z]', caseSensitive: false).hasMatch(source)) return null;
  final document = html_parser.parse(source);
  var dropped = false;
  final controls = <SandboxControl>[];
  final text = StringBuffer();

  // Iterative walk with explicit caps: agent HTML is untrusted, and a
  // recursive walk stack-overflows on deeply nested markup (html 0.15.8
  // parses it fine; the projection must not be the crash). Depth/visited
  // caps truncate instead of throwing.
  const maxDepth = 512;
  const maxVisited = 50000;
  // Controls are tappable prompts; a document minting thousands is
  // hostile or broken. Cap in the tens and report the excess dropped.
  const maxControls = 64;
  // A prompt longer than this is refused, never truncated: sending a
  // silently shortened prompt would change what the user approved.
  const maxPromptChars = 2000;
  var visited = 0;
  // Stack entries are _WalkFrame children iterators, the body node
  // itself, or a null newline marker. Frames (not per-child pushes)
  // keep stack size bounded by depth however wide a parent is; the
  // visited cap then bounds total iterator work. foreignAncestor
  // tracks SVG/MathML ancestry so an HTML integration point inside
  // foreign content cannot mint a control.
  final stack = <Object?>[];
  final bodyNode = document.body;
  if (bodyNode != null) stack.add(bodyNode);
  while (stack.isNotEmpty) {
    final dom.Node node;
    final int depth;
    final bool foreignAncestor;
    final top = stack.last;
    if (top == null) {
      stack.removeLast();
      text.write('\n');
      continue;
    } else if (top is _WalkFrame) {
      if (top.index >= top.children.length) {
        stack.removeLast();
        continue;
      }
      node = top.children[top.index++];
      depth = top.depth;
      foreignAncestor = top.foreignAncestor;
    } else {
      node = stack.removeLast() as dom.Node;
      depth = 0;
      foreignAncestor = false;
    }
    if (++visited > maxVisited) {
      // Nothing past the cap projects anyway; stop iterating instead
      // of walking a hostile wide tail node by node.
      dropped = true;
      break;
    }
    if (depth > maxDepth) {
      dropped = true;
      continue;
    }
    final element = node is dom.Element ? node : null;
    final isElement = element != null;
    final name = isElement ? (element.localName?.toLowerCase() ?? '') : '';
    // Foreign <title>/<desc> are metadata, not prose: an SVG title
    // must not project as document text (svg <text> stays inert
    // prose). foreignAncestor covers HTML integration points, whose
    // title is HTML-namespaced but still inside foreign content.
    final droppedTag =
        isElement &&
        (_droppedTags.contains(name) ||
            ((foreignAncestor || _isForeign(element)) &&
                (name == 'title' || name == 'desc')));
    String? send;
    if (isElement && !droppedTag) {
      final attrs = element.attributes;
      for (final entry in attrs.entries.toList()) {
        final key = entry.key.toString().toLowerCase();
        final value = entry.value.trim().toLowerCase();
        if (key.startsWith('on') ||
            value.startsWith('javascript:') ||
            (key == 'src' && value.contains('://')) ||
            (key == 'href' && value.startsWith('javascript:'))) {
          dropped = true;
          attrs.remove(entry.key);
        }
      }
      // A control is an HTML affordance only: data-hermes-send smuggled
      // onto SVG/MathML foreign content never becomes a tappable control.
      final htmlNamespace =
          !foreignAncestor &&
          (element.namespaceUri == null ||
              element.namespaceUri == 'http://www.w3.org/1999/xhtml');
      if (!htmlNamespace && attrs.containsKey('data-hermes-send')) {
        dropped = true;
      }
      send = htmlNamespace ? attrs['data-hermes-send'] : null;
    }
    final sendNonempty =
        isElement && !droppedTag && send != null && send.trim().isNotEmpty;
    final blockTag =
        isElement &&
        !droppedTag &&
        !sendNonempty &&
        (name == 'p' || name == 'div' || name == 'br' || name.startsWith('h'));
    final isText = !isElement && node is dom.Text;
    final plan = _rblPlan(
      () => rust_rbl.rblHtmlWalk(
        isElement: isElement,
        isText: isText,
        droppedTag: droppedTag,
        sendNonempty: sendNonempty,
        blockTag: blockTag,
      ),
      5,
    );
    if (plan == 0) {
      dropped = true;
      continue;
    }
    if (plan == 1) {
      final prompt = send!.trim();
      if (controls.length >= maxControls || prompt.length > maxPromptChars) {
        dropped = true;
        continue;
      }
      final built = _controlLabel(element!, depth);
      if (built.dropped) dropped = true;
      controls.add(SandboxControl(prompt, built.label));
      continue;
    }
    if (plan == 2 || plan == 3) {
      if (plan == 2) stack.add(null);
      final childForeign = foreignAncestor || _isForeign(element!);
      stack.add(_WalkFrame(element!.nodes, depth + 1, childForeign));
      continue;
    }
    if (plan == 4) {
      text.write((node as dom.Text).text);
    }
  }

  return SandboxDocument(
    text: text.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(),
    controls: controls,
    droppedActiveContent: dropped,
  );
}

bool htmlFilePath(String path) {
  final name = path.split('?').first.split('/').last.toLowerCase();
  return name.endsWith('.html') ||
      name.endsWith('.htm') ||
      name.endsWith('.xhtml');
}

/// A `::name{…}` body longer than this stays prose. Directive attributes
/// are short; a longer body is agent text, not a card.
const directiveMaxBodyChars = 1024;

bool _wordChar(int c) =>
    (c >= 0x61 && c <= 0x7a) ||
    (c >= 0x41 && c <= 0x5a) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5f;

/// `key="value"` and `key='value'` pairs, read in one pass. The old
/// `(\w+)\s*=` pattern restarted at every word character, so a long word
/// run without `=` took quadratic time on every rebuild.
Map<String, String> _directiveAttrs(String raw) {
  final attrs = <String, String>{};
  var floor = 0;
  var eq = raw.indexOf('=');
  while (eq >= 0) {
    var keyEnd = eq;
    while (keyEnd > floor && isMarkupSpace(raw.codeUnitAt(keyEnd - 1))) {
      keyEnd--;
    }
    var keyStart = keyEnd;
    while (keyStart > floor && _wordChar(raw.codeUnitAt(keyStart - 1))) {
      keyStart--;
    }
    var at = eq + 1;
    while (at < raw.length && isMarkupSpace(raw.codeUnitAt(at))) {
      at++;
    }
    var next = eq + 1;
    final keyNonempty = keyStart < keyEnd;
    final atInRange = keyNonempty && at < raw.length;
    final quote = atInRange ? raw.codeUnitAt(at) : 0;
    final quoteOk =
        atInRange && (quote == 0x22 /* " */ || quote == 0x27 /* ' */ );
    final close = quoteOk
        ? raw.indexOf(String.fromCharCode(quote), at + 1)
        : -1;
    final closeFound = quoteOk && close > at;
    // Hot scan guard: no closing quote is plan code 0 by construction.
    final plan = !closeFound
        ? 0
        : _rblPlan(
            () => rust_rbl.rblDirectiveAttr(
              keyNonempty: keyNonempty,
              atInRange: atInRange,
              quoteOk: quoteOk,
              closeFound: closeFound,
            ),
            1,
          );
    if (plan == 1) {
      attrs[raw.substring(keyStart, keyEnd)] = raw.substring(at + 1, close);
      floor = close + 1;
      next = close + 1;
    }
    eq = raw.indexOf('=', next);
  }
  return attrs;
}

bool _directiveNameStart(int c) => c >= 0x61 && c <= 0x7a;

bool _directiveNameChar(int c) =>
    _directiveNameStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x2d;

/// `::name{body}` with a lower-case name and a body free of braces, as the
/// old pattern matched, read once from each `::`. A body over
/// [directiveMaxBodyChars] is left as prose.
void _directives(String text, List<_Hit> into) {
  var at = text.indexOf('::');
  while (at >= 0) {
    var i = at + 2;
    final nameStartOk =
        i < text.length && _directiveNameStart(text.codeUnitAt(i));
    var braceFound = false;
    var bodyClosed = false;
    var j = i;
    if (nameStartOk) {
      i++;
      while (i < text.length && _directiveNameChar(text.codeUnitAt(i))) {
        i++;
      }
      braceFound = i < text.length && text.codeUnitAt(i) == 0x7b /* { */;
      if (braceFound) {
        final limit = i + 1 + directiveMaxBodyChars;
        j = i + 1;
        while (j < text.length && j <= limit) {
          final c = text.codeUnitAt(j);
          if (c == 0x7b || c == 0x7d) break;
          j++;
        }
        bodyClosed =
            j < text.length && j <= limit && text.codeUnitAt(j) == 0x7d;
      }
    }
    // Hot scan guard: an unclosed body is plan code 0 by construction.
    final plan = !bodyClosed
        ? 0
        : _rblPlan(
            () => rust_rbl.rblDirectiveHit(
              nameStartOk: nameStartOk,
              braceFound: braceFound,
              bodyClosed: bodyClosed,
              bodyLen: bodyClosed ? j - (i + 1) : 0,
            ),
            1,
          );
    if (plan == 1) {
      into.add(
        _Hit(
          at,
          j + 1,
          DirectivePiece(
            text.substring(at + 2, i),
            _directiveAttrs(text.substring(i + 1, j)),
            text.substring(at, j + 1),
          ),
        ),
      );
      at = text.indexOf('::', j + 1);
      continue;
    }
    at = text.indexOf('::', at + 1);
  }
}

const _alertTypes = {'note', 'tip', 'important', 'warning', 'caution'};
final _displayMath = RegExp(r'\$\$([^$]+)\$\$');
final _inlineMath = RegExp(r'(?<!\$)\$([^$\n]+)\$(?!\$)');

bool _mathLike(String body) =>
    body.contains(r'\') || body.contains('^') || body.contains('_');

List<String> _cells(String line) {
  final body = line.trim();
  final cells = <String>[];
  final cell = StringBuffer();
  var i = body.startsWith('|') ? 1 : 0;
  for (; i < body.length; i++) {
    final char = body.codeUnitAt(i);
    if (char == 0x5c && i + 1 < body.length) {
      final next = body.codeUnitAt(++i);
      // GFM removes the pipe escape before inline parsing, including code.
      if (next != 0x7c) cell.writeCharCode(char);
      cell.writeCharCode(next);
    } else if (char == 0x7c) {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.writeCharCode(char);
    }
  }
  if (!body.endsWith('|') || cell.isNotEmpty) {
    cells.add(cell.toString().trim());
  }
  return cells;
}

/// `:?-{3,}:?` after trimming.
bool _separatorCell(String cell) {
  var start = 0;
  var end = cell.length;
  final leadingColon = start < end && cell.codeUnitAt(start) == 0x3a /* : */;
  if (leadingColon) start++;
  final trailingColon = end > start && cell.codeUnitAt(end - 1) == 0x3a;
  if (trailingColon) end--;
  var allDashes = end - start >= 3;
  if (allDashes) {
    for (var i = start; i < end; i++) {
      if (cell.codeUnitAt(i) != 0x2d /* - */ ) {
        allDashes = false;
        break;
      }
    }
  }
  // Hot scan guard: a non-dash cell is plan code 0 by construction.
  final plan = !allDashes
      ? 0
      : _rblPlan(
          () => rust_rbl.rblSeparatorCell(
            cellLen: cell.length,
            leadingColon: leadingColon,
            trailingColon: trailingColon,
            allDashes: allDashes,
          ),
          1,
        );
  return plan == 1;
}

/// A table separator row: two or more `:?-{3,}:?` cells split by `|`,
/// with optional outer pipes, as
/// `^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$` matched. Read by
/// splitting: the pattern's two `\s*` around the optional pipe made a long
/// run of spaces quadratic.
bool _separator(String line) {
  var body = line.trim();
  if (body.startsWith('|')) body = body.substring(1);
  if (body.endsWith('|')) body = body.substring(0, body.length - 1);
  final cells = body.split('|');
  if (cells.length < 2) return false;
  for (final cell in cells) {
    if (!_separatorCell(cell.trim())) return false;
  }
  return true;
}

List<ListingCard> parseListings(String code) {
  Object? data;
  try {
    data = jsonDecode(code);
  } on FormatException {
    return const [];
  }
  final isList = data is List;
  final isMap = !isList && data is Map;
  final listingsIsList = !isList && isMap && data['listings'] is List;
  final entriesPlan = _rblPlan(
    () => rust_rbl.rblListingsEntries(
      isList: isList,
      isMap: isMap,
      listingsIsList: listingsIsList,
    ),
    2,
  );
  final entries = entriesPlan == 0
      ? data as List
      : entriesPlan == 1
      ? (data as Map)['listings'] as List
      : [data];
  final cards = <ListingCard>[];
  for (final entry in entries.take(12)) {
    if (entry is! Map) continue;
    final address = (entry['address'] ?? entry['title'] ?? '')
        .toString()
        .trim();
    if (address.isEmpty) continue;
    double? count(Object? value) {
      final parsed = value is num
          ? value.toDouble()
          : value is String
          ? double.tryParse(value.trim())
          : null;
      final hasNumber = parsed != null;
      final positive = hasNumber && parsed > 0;
      final within99 = positive && parsed <= 99;
      final plan = _rblPlan(
        () => rust_rbl.rblListingCount(
          hasNumber: hasNumber,
          positive: positive,
          within99: within99,
        ),
        1,
      );
      if (plan == 0) return null;
      return (parsed! * 10).round() / 10;
    }

    List<String> strings(Object? value) => value is List
        ? [
            for (final item in value.take(8))
              if (item.toString().trim().isNotEmpty) item.toString().trim(),
          ]
        : const [];
    cards.add(
      ListingCard(
        address: address,
        price: entry['price']?.toString(),
        beds: count(entry['beds']),
        baths: count(entry['baths']),
        size: (entry['size'] ?? entry['sqft'])?.toString(),
        note: entry['note']?.toString(),
        facts: strings(entry['facts']),
        catches: strings(entry['catches']),
      ),
    );
  }
  return cards;
}

sealed class TranscriptPiece {
  const TranscriptPiece();
}

class ProsePiece extends TranscriptPiece {
  const ProsePiece(this.text);

  final String text;
}

class RichPiece extends TranscriptPiece {
  const RichPiece(this.value);

  final Object value;
}

List<TranscriptPiece> _piecesFromProse(String text, {bool tablesOnly = false}) {
  if (text.isEmpty) return const [];
  final matches = <_Hit>[];
  void take(RegExp pattern, Object? Function(RegExpMatch match) build) {
    for (final match in pattern.allMatches(text)) {
      final value = build(match);
      if (value != null) {
        matches.add(_Hit(match.start, match.end, value));
      }
    }
  }

  if (!tablesOnly) {
    _directives(text, matches);
    _alerts(text, matches);
    take(_displayMath, (match) {
      final body = match.group(1)!.trim();
      return _mathLike(body) ? MathPiece(body, display: true) : null;
    });
    take(_inlineMath, (match) {
      final body = match.group(1)!.trim();
      return _mathLike(body) ? MathPiece(body, display: false) : null;
    });
  }
  final lines = text.split('\n');
  var offset = 0;
  var row = 0;
  while (row < lines.length) {
    final lineStart = offset;
    final hasPipe = lines[row].contains('|');
    final hasNext = row + 1 < lines.length;
    final separatorOk = hasPipe && hasNext && _separator(lines[row + 1]);
    final cellsEq =
        separatorOk &&
        _cells(lines[row]).length == _cells(lines[row + 1]).length;
    // Hot scan: a row without a pipe is plan code 0 by construction, so
    // the plan is only consulted for candidate table rows.
    final tablePlan = !hasPipe
        ? 0
        : _rblPlan(
            () => rust_rbl.rblTableStart(
              hasPipe: hasPipe,
              hasNext: hasNext,
              separatorOk: separatorOk,
              cellsEq: cellsEq,
            ),
            1,
          );
    if (tablePlan == 1) {
      final headers = _cells(lines[row]);
      final rows = <List<String>>[];
      var end = offset + lines[row].length + 1 + lines[row + 1].length;
      var next = row + 2;
      while (next < lines.length && lines[next].contains('|')) {
        rows.add(_cells(lines[next]));
        end += 1 + lines[next].length;
        next++;
      }
      if (end <= text.length) {
        matches.add(_Hit(lineStart, end, TablePiece(headers, rows)));
      }
      row = next;
      offset = end + 1;
      continue;
    }
    // Provider links (YouTube, TikTok, Maps…) stay ordinary Markdown links:
    // Ares embeds no third-party player, so there is nothing to consent to.
    offset += lines[row].length + 1;
    row++;
  }

  if (matches.isEmpty) return [ProsePiece(text)];
  matches.sort((a, b) => a.start.compareTo(b.start));
  final kept = <_Hit>[];
  var cursor = 0;
  for (final hit in matches) {
    // Hot scan: one FFI per hit blew R1 on maths-dense text.
    if (hit.start < cursor || hit.end > text.length) continue;
    kept.add(hit);
    cursor = hit.end;
  }
  final pieces = <TranscriptPiece>[];
  cursor = 0;
  for (final hit in kept) {
    if (hit.start > cursor) {
      pieces.add(ProsePiece(text.substring(cursor, hit.start)));
    }
    pieces.add(RichPiece(hit.value));
    cursor = hit.end;
  }
  if (cursor < text.length) pieces.add(ProsePiece(text.substring(cursor)));
  return pieces.where((piece) {
    return piece is! ProsePiece || piece.text.trim().isNotEmpty;
  }).toList();
}

final _quoteMark = RegExp(r'^>\s?');

/// `> [!NOTE]` and the other alert headers, without the leading `>` marks.
String? _alertHeader(String line) {
  final startsGt = line.startsWith('>');
  var i = 0;
  if (startsGt) {
    while (i < line.length &&
        (line.codeUnitAt(i) == 0x3e || isMarkupSpace(line.codeUnitAt(i)))) {
      i++;
    }
  }
  final bracketFound = startsGt && line.startsWith('[!', i);
  final close = bracketFound ? line.indexOf(']', i + 2) : -1;
  final closeFound = bracketFound && close >= 0;
  final type = closeFound ? line.substring(i + 2, close).toLowerCase() : '';
  final typeKnown = closeFound && _alertTypes.contains(type);
  var restSpaceOnly = typeKnown;
  if (typeKnown) {
    for (var j = close + 1; j < line.length; j++) {
      if (!isMarkupSpace(line.codeUnitAt(j))) {
        restSpaceOnly = false;
        break;
      }
    }
  }
  // Hot scan: restSpaceOnly already implies every header fact, so
  // the per-line decision stays in Dart (FFI per line blew R1).
  return restSpaceOnly ? type : null;
}

/// GitHub-style alert blocks, read one line at a time. The old pattern
/// nested `(?:>\s*)+` and restarted at every line, so a reply made of many
/// `>` lines took quadratic time on every rebuild.
void _alerts(String text, List<_Hit> into) {
  final lines = text.split('\n');
  var offset = 0;
  var row = 0;
  while (row < lines.length) {
    final start = offset;
    final type = _alertHeader(lines[row]);
    offset += lines[row].length + 1;
    row++;
    // The header needs its own line break, as the pattern required.
    if (type == null || row >= lines.length) continue;
    final body = <String>[];
    var end = offset;
    while (row < lines.length && lines[row].startsWith('>')) {
      body.add(lines[row].replaceFirst(_quoteMark, ''));
      offset += lines[row].length + 1;
      end = offset;
      row++;
    }
    into.add(
      _Hit(
        start,
        end > text.length ? text.length : end,
        AlertPiece(type, body.join('\n').trim()),
      ),
    );
  }
}

class _Hit {
  const _Hit(this.start, this.end, this.value);

  final int start;
  final int end;
  final Object value;
}

final _prosePieces = ContentMemo<List<TranscriptPiece>>(64);
final _tablePieces = ContentMemo<List<TranscriptPiece>>(16);

/// Document previews opt into table layout without executing chat directives.
List<TranscriptPiece> splitTableProse(String text) => _tablePieces.lookup(
  text,
  () => List<TranscriptPiece>.unmodifiable(
    _piecesFromProse(text, tablesOnly: true),
  ),
);

/// Splits reply prose into Markdown and rich pieces. Memoised by text, so
/// every unchanged paragraph of a streaming reply skips the scan.
List<TranscriptPiece> splitRichProse(String text) => _prosePieces.lookup(
  text,
  () => List<TranscriptPiece>.unmodifiable(_piecesFromProse(text)),
);
