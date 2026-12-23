import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'render_contract.dart';

/// Renders a Hermes GenUI board. [markdown] is a trusted, local renderer; it
/// must not itself fetch resources or execute links.
class GenuiBoard extends StatefulWidget {
  const GenuiBoard({
    super.key,
    required this.id,
    required this.loadBoard,
    required this.markdown,
    this.loadMarkdown,
    this.onIntent,
  });

  final String id;
  final Future<Map<String, dynamic>> Function(String) loadBoard;
  final Widget Function(String) markdown;
  final Future<String> Function(String)? loadMarkdown;
  final Future<void> Function(String)? onIntent;

  @override
  State<GenuiBoard> createState() => _GenuiBoardState();
}

class _GenuiBoardState extends State<GenuiBoard> {
  late Future<Map<String, dynamic>> _board;
  _GenuiError? _actionError;
  int _generation = 0;
  final Stopwatch _clock = Stopwatch()..start();
  int? _lastAcceptedAt;
  bool _inFlight = false;
  bool _fallbackLoading = false;
  int _fallbackGeneration = 0;
  String? _fallbackText;
  _GenuiError? _fallbackError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _generation++;
    _actionError = null;
    _clearFallback();
    _board = Future.sync(() => widget.loadBoard(widget.id));
  }

  void _clearFallback() {
    _fallbackGeneration++;
    _fallbackLoading = false;
    _fallbackText = null;
    _fallbackError = null;
  }

  @override
  void didUpdateWidget(covariant GenuiBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.loadBoard != widget.loadBoard) {
      _load();
    } else if (oldWidget.loadMarkdown != widget.loadMarkdown) {
      _clearFallback();
    }
  }

  Future<void> _loadFallback() async {
    if (_fallbackLoading) return;
    final load = widget.loadMarkdown;
    if (load == null) {
      setState(() => _fallbackError = _GenuiError.fallbackUnavailable);
      return;
    }
    final generation = _fallbackGeneration;
    setState(() {
      _fallbackLoading = true;
      _fallbackError = null;
    });
    try {
      final result = await load(widget.id);
      if (mounted && generation == _fallbackGeneration) {
        setState(() {
          _fallbackLoading = false;
          _fallbackText = result.isEmpty
              ? null
              : result.length > 12000
              ? '${result.substring(0, 12000)}…'
              : result;
          _fallbackError = result.isEmpty
              ? _GenuiError.fallbackUnavailable
              : null;
        });
      }
    } catch (_) {
      if (mounted && generation == _fallbackGeneration) {
        setState(() {
          _fallbackLoading = false;
          _fallbackError = _GenuiError.fallbackLoadFailed;
        });
      }
    }
  }

  String _safeFallback(String value) {
    const limit = 12000;
    final bounded = value.length > limit
        ? '${value.substring(0, limit)}…'
        : value;
    const replacements = {
      '[': '［',
      ']': '］',
      '<': '＜',
      '>': '＞',
      '!': '！',
      ':': '：',
      '/': '／',
      '\\': '＼',
      '@': '＠',
      '.': '．',
    };
    return bounded.replaceAllMapped(
      RegExp(r'[\[\]<>!:./\\@]'),
      (match) => replacements[match[0]]!,
    );
  }

  Future<void> _send(String message) async {
    final now = _clock.elapsedMilliseconds;
    if (_inFlight ||
        (_lastAcceptedAt != null &&
            now - _lastAcceptedAt! < intentThrottleMs)) {
      setState(() => _actionError = _GenuiError.messageRefusedWait);
      return;
    }
    _inFlight = true;
    final generation = _generation;
    final deliver = widget.onIntent;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.sharedL10n.genui_send_message_title),
          content: SingleChildScrollView(child: SelectableText(message.trim())),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.sharedL10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.sharedL10n.send),
            ),
          ],
        ),
      );
      if (!mounted ||
          generation != _generation ||
          confirmed != true ||
          deliver == null ||
          deliver != widget.onIntent) {
        return;
      }
      _lastAcceptedAt = _clock.elapsedMilliseconds;
      await deliver(message.trim());
      if (mounted && generation == _generation && _actionError != null) {
        setState(() => _actionError = null);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _actionError = _GenuiError.messageRefusedSendFailed);
      }
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _board,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          // Announced as a live region with a spoken label: a bare
          // spinner is silent to a screen reader.
          return Semantics(
            liveRegion: true,
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: context.sharedL10n.genui_loading_board,
              ),
            ),
          );
        }
        if (snapshot.hasError || snapshot.data?['blocks'] is! List) {
          return Semantics(
            liveRegion: true,
            child: Text(context.sharedL10n.genui_board_load_failed),
          );
        }
        final renderer = _BoardRenderer(
          context,
          widget.markdown,
          widget.onIntent == null ? null : _send,
        );
        final board = snapshot.data!;
        final content = renderer.blocks(board['blocks'], 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ...content,
            if (board['follow_ups'] != null)
              renderer.actions(board['follow_ups']),
            if (renderer.hasUnsupported) ...[
              OutlinedButton(
                onPressed: _fallbackLoading ? null : _loadFallback,
                child: Text(context.sharedL10n.genui_load_fallback),
              ),
              if (_fallbackLoading)
                Semantics(
                  liveRegion: true,
                  child: Text(context.sharedL10n.genui_loading_fallback),
                ),
              if (_fallbackError != null)
                Semantics(
                  liveRegion: true,
                  child: Text(_fallbackError!.text(context.sharedL10n)),
                ),
              if (_fallbackText != null)
                widget.markdown(_safeFallback(_fallbackText!)),
            ],
            if (_actionError != null)
              Semantics(
                liveRegion: true,
                child: Text(_actionError!.text(context.sharedL10n)),
              ),
          ],
        );
      },
    );
  }
}

class _BoardRenderer {
  _BoardRenderer(this.context, this.markdown, this.send);

  final BuildContext context;
  AppLocalizations get l => context.sharedL10n;
  final Widget Function(String) markdown;
  final Future<void> Function(String)? send;
  static const int maxItems = 30;
  static const int maxDepth = 6;
  static const int maxText = 2000;
  int remaining = 200;
  int remainingTableCells = 1200;
  bool hasUnsupported = false;

  String text(Object? value, [int limit = maxText]) {
    if (value is! String && value is! num) return '';
    final s = value.toString();
    return s.length > limit ? '${s.substring(0, limit)}…' : s;
  }

  String first(Map block, List<String> keys) {
    for (final key in keys) {
      final value = text(block[key]);
      if (value.trim().isNotEmpty) return value;
    }
    return '';
  }

  List? firstList(Map block, List<String> keys) {
    for (final key in keys) {
      if (block[key] is List) return block[key] as List;
    }
    return null;
  }

  Widget prose(Object? value) {
    final s = text(value);
    // Keep potentially active markdown (links, images, HTML, autolinks) inert.
    if (RegExp(r'[\[\]<>!:./\\@]').hasMatch(s)) return Text(s);
    return markdown(s);
  }

  List<Widget> blocks(Object? value, int depth) {
    if (value is! List) return [Text(l.genui_invalid_block_list)];
    if (depth > maxDepth) return [Text(l.genui_nested_omitted)];
    final result = <Widget>[];
    var count = 0;
    for (final block in value) {
      if (count >= maxItems || remaining <= 0) {
        result.add(Text(l.genui_additional_content_omitted));
        break;
      }
      count++;
      remaining--;
      result.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: render(block, depth),
        ),
      );
    }
    return result;
  }

  Widget render(Object? raw, int depth) {
    if (raw is! Map) {
      hasUnsupported = true;
      return Text(l.genui_unsupported_block);
    }
    final kind = text(raw['type'], 80);
    switch (kind) {
      case 'heading':
        return Text(
          text(raw['text']),
          style: Theme.of(context).textTheme.titleLarge,
        );
      case 'text':
        return prose(raw['text']);
      case 'callout':
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (first(raw, ['title']).isNotEmpty)
                  Text(
                    text(raw['title']),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                prose(raw['text']),
              ],
            ),
          ),
        );
      case 'divider':
        return const Divider();
      case 'stat':
        return stat(raw);
      case 'kpis':
        final items = raw['items'];
        if (items is! List) return fallback(raw);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in items.take(maxItems))
              item is Map ? stat(item) : Text(l.genui_invalid_stat),
            if (items.length > maxItems) Text(l.genui_additional_items_omitted),
          ],
        );
      case 'list':
        return list(raw);
      case 'table':
        return table(raw);
      case 'button':
        return action(raw);
      case 'actions':
        return actions(raw['items']);
      case 'section':
      case 'row':
      case 'grid':
      case 'columns':
        final children = firstList(raw, [
          'children',
          'items',
          'blocks',
          'content',
        ]);
        if (children == null) return fallback(raw);
        final contents = blocks(children, depth + 1);
        final title = first(raw, ['title', 'label']);
        if (kind == 'section' && raw['collapsed'] == true) {
          return ExpansionTile(
            title: Text(title.isEmpty ? l.genui_details : title),
            children: contents,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title.isNotEmpty)
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ...contents,
          ],
        );
      case 'tabs':
        final tabs = raw['tabs'];
        if (tabs is! List) return fallback(raw);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final tab in tabs.take(maxItems))
              if (tab is Map)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      first(tab, ['label']),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ...blocks(tab['children'], depth + 1),
                  ],
                )
              else
                Text(l.genui_invalid_tab),
            if (tabs.length > maxItems) Text(l.genui_additional_tabs_omitted),
          ],
        );
      default:
        return fallback(raw);
    }
  }

  Widget stat(Map raw) {
    final label = first(raw, ['label', 'title']);
    final value = text(raw['value']);
    final unit = text(raw['unit'], 80);
    return Text(
      '$label: ${value.isEmpty ? l.genui_no_data : '$value${unit.isEmpty ? '' : ' $unit'}'}',
    );
  }

  Widget list(Map raw) {
    final items = firstList(raw, ['items', 'rows']);
    if (items == null) return fallback(raw);
    final title = first(raw, ['title']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty)
          Text(title, style: Theme.of(context).textTheme.titleMedium),
        for (var i = 0; i < items.length && i < maxItems; i++)
          listItem(items[i], i, raw['ranked'] == true),
        if (items.length > maxItems) Text(l.genui_additional_items_omitted),
      ],
    );
  }

  Widget listItem(Object? item, int index, bool ranked) {
    final prefix = ranked ? '${index + 1}.' : '•';
    if (item is String) return Text('$prefix ${text(item)}');
    if (item is! Map) return Text(l.genui_unsupported_item(prefix));
    final name = first(item, ['title', 'name', 'label', 'text']);
    final subtitle = first(item, ['subtitle']);
    final value = first(item, [
      'value',
      'price',
      'rating',
      'score',
      'meta',
      'badge',
    ]);
    return Text(
      '$prefix $name${subtitle.isEmpty ? '' : ' — $subtitle'}${value.isEmpty ? '' : ' · $value'}',
    );
  }

  Widget table(Map raw) {
    final columns = raw['columns'];
    final rows = raw['rows'];
    if (columns is! List || columns.isEmpty || rows is! List) {
      return fallback(raw);
    }
    final cols = columns.take(8).toList();
    final rowCount = (remainingTableCells ~/ cols.length).clamp(0, maxItems);
    final visibleRows = rows.take(rowCount).toList();
    remainingTableCells -= visibleRows.length * cols.length;
    final omitted = columns.length > 8 || rows.length > visibleRows.length;
    if (omitted) hasUnsupported = true;
    final title = first(raw, ['caption', 'title']);
    String cell(Object? value) {
      if (value is Map) return text(value['text'] ?? value['value']);
      return value == null ? '–' : text(value);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty)
          Text(title, style: Theme.of(context).textTheme.titleMedium),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: [
              for (final col in cols)
                DataColumn(
                  label: Text(
                    col is Map ? first(col, ['label', 'id']) : text(col),
                  ),
                ),
            ],
            rows: [
              for (final row in visibleRows)
                DataRow(
                  cells: [
                    for (var i = 0; i < cols.length; i++)
                      DataCell(
                        Text(
                          cell(
                            row is List
                                ? (i < row.length ? row[i] : '')
                                : row is Map
                                ? (cols[i] is Map
                                      ? (row['cells'] is Map
                                            ? (row['cells'] as Map)[(cols[i]
                                                  as Map)['id']]
                                            : row[(cols[i] as Map)['id']])
                                      : row[cols[i]])
                                : '',
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (omitted) Text(l.genui_additional_table_omitted),
      ],
    );
  }

  bool safeMessage(Object? value) {
    if (value is! String ||
        value.length > maxText ||
        value.trim().isEmpty ||
        value.trim().length > maxIntentLength) {
      return false;
    }
    // Refuse control and Unicode format characters, including invisible
    // prefixes that can hide commands from a visual inspection.
    for (final c in value.runes) {
      if (c <= 0x1f ||
          (c >= 0x7f && c <= 0x9f) ||
          c == 0xad ||
          (c >= 0x600 && c <= 0x605) ||
          c == 0x61c ||
          c == 0x6dd ||
          c == 0x70f ||
          (c >= 0x890 && c <= 0x891) ||
          c == 0x8e2 ||
          c == 0x180e ||
          (c >= 0x200b && c <= 0x200f) ||
          (c >= 0x202a && c <= 0x202e) ||
          (c >= 0x2060 && c <= 0x206f) ||
          c == 0xfeff ||
          (c >= 0xfff9 && c <= 0xfffb) ||
          c == 0x110bd ||
          c == 0x110cd ||
          (c >= 0x13430 && c <= 0x1343f) ||
          (c >= 0x1bca0 && c <= 0x1bca3) ||
          (c >= 0x1d173 && c <= 0x1d17a) ||
          c == 0xe0001 ||
          (c >= 0xe0020 && c <= 0xe007f)) {
        return false;
      }
    }
    final s = value.trim();
    return !RegExp(
      r'^[/@!]|@\w[\w-]*:|@(?:diff|staged)\b',
      caseSensitive: false,
    ).hasMatch(s);
  }

  Widget action(Object? raw) {
    if (raw is! Map) return Text(l.genui_unsupported_action);
    final label = first(raw, ['label', 'text']);
    final message = raw['run'] ?? raw['ask'] ?? raw['message'];
    final enabled = label.isNotEmpty && safeMessage(message) && send != null;
    return OutlinedButton(
      onPressed: enabled ? () => send!(message as String) : null,
      child: Text(label.isEmpty ? l.genui_unsupported_action_label : label),
    );
  }

  Widget actions(Object? raw) {
    if (raw is! List) return Text(l.genui_unsupported_actions);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final item in raw.take(maxItems)) action(item),
        if (raw.length > maxItems) Text(l.genui_additional_actions_omitted),
      ],
    );
  }

  Widget fallback(Map raw) {
    hasUnsupported = true;
    final kind = text(raw['type'], 80);
    final description = first(raw, ['title', 'label', 'text', 'caption']);
    if (kind.isEmpty) {
      return Text(
        description.isEmpty
            ? l.genui_unsupported_block
            : l.genui_unsupported_block_desc(description),
      );
    }
    return Text(
      description.isEmpty
          ? l.genui_unsupported_block_kind(kind)
          : l.genui_unsupported_block_kind_desc(kind, description),
    );
  }
}

/// Board errors kept as codes so the text resolves in the locale
/// current at build time, not the locale at failure time.
enum _GenuiError {
  fallbackUnavailable,
  fallbackLoadFailed,
  messageRefusedWait,
  messageRefusedSendFailed;

  String text(AppLocalizations l) => switch (this) {
    _GenuiError.fallbackUnavailable => l.genui_fallback_unavailable,
    _GenuiError.fallbackLoadFailed => l.genui_fallback_load_failed,
    _GenuiError.messageRefusedWait => l.genui_message_refused_wait,
    _GenuiError.messageRefusedSendFailed => l.genui_message_refused_send_failed,
  };
}
