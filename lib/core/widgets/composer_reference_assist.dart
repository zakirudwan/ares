import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../composer/emoji_completion.dart';
import '../composer/reference_completion.dart';
import '../composer/agent_mentions.dart';
import '../composer/inline_refs.dart';
import '../composer/composer_commands.dart';
import '../../src/rust/api/composer_reference_assist.dart' as rust_cra;

final class _CraPlanError extends StateError {
  _CraPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _craBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _CraPlanError('composer_reference_assist plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _craCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _CraPlanError('composer_reference_assist plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _CraPlanError(
      'composer_reference_assist plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

int _craInt(Object Function() call, int max) => _craCode(call, max);

/// Chips for references already in the draft, plus @ / : / argument rows.
/// Suggestions come from [completePath] and [completeSlash]; a missing or
/// failed completer leaves the list empty rather than inventing entries.
///
/// Like Desktop's live completion adapter, a lookup waits [debounce] after
/// the last keystroke unless its answer is cached; answers are cached per
/// prefix so typing back over a prefix never asks the gateway again.
int _craExact(Object Function() call, int expected) {
  final code = _craInt(call, expected < 0 ? 0 : expected);
  if (code != expected) {
    throw _CraPlanError('composer_reference_assist plan mismatch: $code');
  }
  return code;
}

class ComposerReferenceAssist extends StatefulWidget {
  const ComposerReferenceAssist({
    super.key,
    required this.controller,
    this.completePath,
    this.completeSlash,
    this.cacheScope,
    this.mentionNames = const [],
    this.debounce = const Duration(milliseconds: 60),
  });

  final TextEditingController controller;
  final Future<List<ReferenceSuggestion>> Function(String query)? completePath;
  final Future<ArgumentCompletion> Function(String text)? completeSlash;

  /// Answers belong to one session/gateway: a new scope empties the cache.
  final Object? cacheScope;

  /// Insert-only agent names for the @ picker; empty = reference-only.
  final List<String> mentionNames;
  final Duration debounce;

  @override
  State<ComposerReferenceAssist> createState() =>
      _ComposerReferenceAssistState();
}

class _ComposerReferenceAssistState extends State<ComposerReferenceAssist> {
  static const _cacheLimit = 64;

  List<ReferenceSuggestion> _references = const [];
  List<EmojiHit> _emoji = const [];
  ArgumentCompletion _arguments = ArgumentCompletion.empty;

  /// The line (up to the caret, leading spaces dropped) [_arguments]
  /// answered, and where it starts in the composer text.
  String _argumentLine = '';
  int _argumentShift = 0;
  int _generation = 0;
  Timer? _debounce;
  // Map literals are insertion-ordered: the oldest key goes first.
  final _pathCache = <String, List<ReferenceSuggestion>>{};
  final _slashCache = <String, ArgumentCompletion>{};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    _collect(notify: false);
  }

  @override
  void didUpdateWidget(covariant ComposerReferenceAssist oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool scopeChanged;
    final bool controllerChanged;
    try {
      scopeChanged = _craBool(
        () => rust_cra.craScopeChanged(
          changed: oldWidget.cacheScope != widget.cacheScope,
        ),
      );
      controllerChanged = _craBool(
        () => rust_cra.craControllerChanged(
          changed: oldWidget.controller != widget.controller,
        ),
      );
    } on _CraPlanError {
      // Same scope fence as the normal path: stale async callbacks from the
      // old scope must not apply rows or repopulate the cleared cache.
      _generation++;
      _debounce?.cancel();
      _pathCache.clear();
      _slashCache.clear();
      _references = const [];
      _emoji = const [];
      _arguments = ArgumentCompletion.empty;
      _argumentLine = '';
      _argumentShift = 0;
      if (oldWidget.controller != widget.controller) {
        oldWidget.controller.removeListener(_refresh);
        widget.controller.addListener(_refresh);
      }
      rethrow;
    }
    if (scopeChanged) {
      _generation++;
      _debounce?.cancel();
      _pathCache.clear();
      _slashCache.clear();
      // Rows from the old scope must not stay tappable under the new
      // one (storedId null->id, gateway swap): clear and recollect.
      _references = const [];
      _emoji = const [];
      _arguments = ArgumentCompletion.empty;
      _argumentLine = '';
      _argumentShift = 0;
    }
    if (controllerChanged) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
      _refresh();
    } else if (scopeChanged || oldWidget.mentionNames != widget.mentionNames) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => _collect(notify: true);

  static void _remember<T>(Map<String, T> cache, String key, T v) {
    cache.remove(key);
    cache[key] = v;
    try {
      while (_craBool(
        () => rust_cra.craCacheEvict(length: cache.length, limit: _cacheLimit),
      )) {
        cache.remove(cache.keys.first);
      }
    } on _CraPlanError {
      while (cache.length > _cacheLimit) {
        cache.remove(cache.keys.first);
      }
      rethrow;
    }
  }

  void _collect({required bool notify}) {
    try {
      _collectInner(notify: notify);
    } on _CraPlanError {
      _generation++;
      _debounce?.cancel();
      rethrow;
    } on EmojiPlanError {
      _generation++;
      _debounce?.cancel();
      rethrow;
    }
  }

  List<ReferenceSuggestion> _withMentions(
    String query,
    List<ReferenceSuggestion> starter,
  ) {
    final mentions = [
      for (final name in filterMentionNames(widget.mentionNames, query))
        ReferenceSuggestion(
          insert: formatSuggestionInsertForInlineChip('@$name'),
          label: '@$name',
          kind: 'mention',
        ),
    ];
    if (mentions.isEmpty) return starter;
    return [...mentions, ...starter].take(8).toList();
  }

  void _collectInner({required bool notify}) {
    final value = widget.controller.value;
    final caret = _craExact(
      () => rust_cra.craCaretClamped(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: value.text.length,
      ),
      value.selection.isValid
          ? value.selection.extentOffset.clamp(0, value.text.length)
          : value.text.length,
    );
    final at = activeTrigger(value.text, caret, '@');
    final emoji =
        _craBool(() => rust_cra.craEmojiTrigger(atPresent: at != null))
        ? activeTrigger(value.text, caret, ':')
        : null;
    final line = value.text.substring(0, caret);
    final slash = _argumentQuery(line);
    final shift = _craExact(
      () => rust_cra.craShiftCount(
        lineLen: line.length,
        trimmedLen: line.trimLeft().length,
      ),
      line.length - line.trimLeft().length,
    );
    final referencesCode = _craInt(
      () => rust_cra.craReferencesCode(
        atPresent: at != null,
        cachePresent: at != null && _pathCache.containsKey(at.query),
      ),
      2,
    );
    final references = referencesCode == 0
        ? const <ReferenceSuggestion>[]
        : referencesCode == 1
        ? _withMentions(at!.query, _pathCache[at.query]!)
        : _withMentions(at!.query, starterSuggestions(at.query));
    final emojiHits =
        _craBool(() => rust_cra.craEmojiHitsShown(emojiPresent: emoji != null))
        ? emojiMatches(emoji!.query)
        : const <EmojiHit>[];
    final cachedSlash =
        _craBool(() => rust_cra.craSlashLookup(slashPresent: slash != null))
        ? _slashCache[slash!.toLowerCase()]
        : null;
    final argumentsCode = _craInt(
      () => rust_cra.craArgumentsApplyCode(
        slashPresent: slash != null,
        cachedPresent: cachedSlash != null,
        lineEq: _argumentLine == slash,
      ),
      3,
    );
    final notifyPlan = _craBool(() => rust_cra.craNotify(notify: notify));
    final complete = widget.completePath;
    final needPath = _craBool(
      () => rust_cra.craNeedPath(
        atPresent: at != null,
        completePresent: complete != null,
        cacheContains: at != null && _pathCache.containsKey(at.query),
      ),
    );
    final slashComplete = widget.completeSlash;
    final needSlash = _craBool(
      () => rust_cra.craNeedSlash(
        slashPresent: slash != null,
        completePresent: slashComplete != null,
        cachedPresent: cachedSlash != null,
      ),
    );
    final needAny = _craBool(
      () => rust_cra.craNeedAny(needPath: needPath, needSlash: needSlash),
    );
    final generation = ++_generation;
    _debounce?.cancel();
    void apply() {
      _references = references;
      _emoji = emojiHits;
      final code = argumentsCode;
      if (code == 0) {
        _arguments = ArgumentCompletion.empty;
      } else if (code == 1) {
        _arguments = cachedSlash!;
        _argumentLine = slash!;
        _argumentShift = shift;
      } else if (code == 2) {
        // Rows for another line would replace the wrong span.
        _arguments = ArgumentCompletion.empty;
      }
    }

    if (notifyPlan) {
      setState(apply);
    } else {
      apply();
    }
    if (!needAny) {
      return;
    }
    void run() {
      if (!(mounted && generation == _generation)) {
        return;
      }
      if (needPath) {
        complete!(at!.query).then(
          (rows) {
            if (!(mounted && generation == _generation)) {
              return;
            }
            _remember(_pathCache, at.query, rows);
            final rowsCode = _craInt(
              () => rust_cra.craPathRowsCode(rowsEmpty: rows.isEmpty),
              1,
            );
            setState(() {
              // chat_view returns starter rows when gateway has none;
              // mention rows must survive that replacement too.
              final starterOnly = rows.every(
                (r) =>
                    [...kReferenceKinds, ...kSimpleReferences].contains(r.kind),
              );
              _references = rowsCode == 0 || starterOnly
                  ? _withMentions(at.query, starterSuggestions(at.query))
                  : rows;
            });
          },
          onError: (Object error) {
            // Dispose/scope fence first: a plan error landing after
            // dispose must not become an unhandled async throw.
            if (!(mounted && generation == _generation)) {
              return;
            }
            if (error is ReferencePlanError) throw error;
            final errorCode = _craInt(() => rust_cra.craPathErrorCode(), 0);
            setState(
              () => _references = errorCode == 0
                  ? _withMentions(at.query, starterSuggestions(at.query))
                  : _references,
            );
          },
        );
      }
      if (needSlash) {
        slashComplete!(slash!).then(
          (answer) {
            if (!(mounted && generation == _generation)) {
              return;
            }
            _remember(_slashCache, slash.toLowerCase(), answer);
            setState(() {
              _arguments = answer;
              _argumentLine = slash;
              _argumentShift = shift;
            });
          },
          onError: (_) {
            if (!(mounted && generation == _generation)) {
              return;
            }
            final errorCode = _craInt(() => rust_cra.craSlashErrorCode(), 0);
            setState(
              () => _arguments = errorCode == 0
                  ? ArgumentCompletion.empty
                  : _arguments,
            );
          },
        );
      }
    }

    _debounce = Timer(widget.debounce, run);
  }

  void _apply(int start, int end, String insert) {
    final text = widget.controller.text;
    final next = applyInsert(text, start, end, insert);
    final added = _craExact(
      () => rust_cra.craAddedCount(
        nextLen: next.length,
        textLen: text.length,
        end: end,
        start: start,
      ),
      next.length - (text.length - (end - start)),
    );
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: _craExact(
          () => rust_cra.craClampCount(
            value: start + added,
            low: 0,
            high: next.length,
          ),
          (start + added).clamp(0, next.length),
        ),
      ),
    );
  }

  /// The `/command arg…` line the caret is in, without leading spaces; null
  /// before the command has an argument.
  String? _argumentQuery(String line) {
    final trimmed = line.trimLeft();
    if (!_craBool(
      () => rust_cra.craArgumentQueryValid(
        startsSlash: trimmed.startsWith('/'),
        containsSpace: trimmed.contains(' '),
        containsNewline: trimmed.contains('\n'),
      ),
    )) {
      return null;
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final chips = referenceChips(widget.controller.text);
    final arguments = _arguments.hints;
    if (_craBool(
      () => rust_cra.craBuildShrink(
        chipsEmpty: chips.isEmpty,
        refsEmpty: _references.isEmpty,
        emojiEmpty: _emoji.isEmpty,
        argsEmpty: arguments.isEmpty,
      ),
    )) {
      return const SizedBox.shrink();
    }
    final value = widget.controller.value;
    final caret = _craExact(
      () => rust_cra.craBuildCaret(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: value.text.length,
      ),
      value.selection.isValid
          ? value.selection.extentOffset
          : value.text.length,
    );
    final at = activeTrigger(value.text, caret, '@');
    final emoji =
        _craBool(() => rust_cra.craEmojiTrigger(atPresent: at != null))
        ? activeTrigger(value.text, caret, ':')
        : null;
    // Rows are ListTiles: their ink needs a Material between them and the
    // composer's decorated pill.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_craBool(
            () => rust_cra.craChipsShown(nonempty: chips.isNotEmpty),
          ))
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final chip in chips)
                  InputChip(
                    label: Text(chip.raw, overflow: TextOverflow.ellipsis),
                    // Name the delete target (WCAG 4.1.2) instead of
                    // Material's generic "Delete" tooltip.
                    deleteButtonTooltipMessage:
                        '${l10n.composer_reference_remove} · ${chip.raw}',
                    onPressed: () => _chipMenu(context, l10n, chip),
                    onDeleted: () => _remove(chip),
                  ),
              ],
            ),
          if (_craBool(
            () => rust_cra.craReferencesShown(
              nonempty: _references.isNotEmpty,
              atPresent: at != null,
            ),
          ))
            _rows(
              _references.map(
                (row) => (
                  row.label,
                  row.meta,
                  () => _apply(at!.start, at.end, row.insert),
                  // Mention rows carry no meta; name the kind for
                  // screen readers (WCAG 4.1.2) so "@name" is not
                  // mistaken for a file reference. Visual unchanged,
                  // still insert-only.
                  row.kind == 'mention' ? '${row.label}, ${l10n.agent}' : null,
                ),
              ),
            ),
          if (_craBool(
            () => rust_cra.craEmojiShown(
              nonempty: _emoji.isNotEmpty,
              emojiPresent: emoji != null,
            ),
          ))
            _rows(
              _emoji.map(
                (row) => (
                  '${row.character} :${row.code}',
                  '',
                  () => _apply(emoji!.start, emoji.end, row.character),
                  null,
                ),
              ),
            ),
          if (_craBool(
            () => rust_cra.craArgumentsShown(nonempty: arguments.isNotEmpty),
          ))
            _rows(
              arguments.map(
                (row) => (
                  row.label,
                  _craBool(
                        () => rust_cra.craArgumentMetaShown(
                          labelEqText: row.label == row.text,
                        ),
                      )
                      ? row.text
                      : '',
                  () => _replaceArgument(row),
                  null,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Puts [hint] in place of the argument being typed: from the gateway's
  /// `replace_from` to the caret. The command before it and anything after
  /// the caret stay.
  void _replaceArgument(ArgumentHint hint) {
    final value = widget.controller.value;
    final text = value.text;
    final caret = _craExact(
      () => rust_cra.craCaretClamped(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: text.length,
      ),
      value.selection.isValid
          ? value.selection.extentOffset.clamp(0, text.length)
          : text.length,
    );
    final start = _argumentShift;
    final end = start + _argumentLine.length;
    if (!_craBool(
      () => rust_cra.craReplaceProceed(
        endEqCaret: end == caret,
        substringEq: end == caret
            ? text.substring(start, end) == _argumentLine
            : false,
      ),
    )) {
      return; // the line changed under the rows; they no longer apply
    }
    final line = _arguments.apply(_argumentLine, hint);
    final next = text.replaceRange(start, end, line);
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + line.length),
    );
  }

  void _remove(ReferenceChip chip) {
    final next = removeChip(widget.controller.text, chip);
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _chipMenu(
    BuildContext context,
    AppLocalizations l10n,
    ReferenceChip chip,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 48,
              title: Text(l10n.composer_reference_copy),
              onTap: () => Navigator.pop(context, 'copy'),
            ),
            ListTile(
              minTileHeight: 48,
              title: Text(l10n.composer_reference_remove),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    final actionCode = _craInt(
      () => rust_cra.craChipActionCode(
        isCopy: action == 'copy',
        isRemove: action == 'remove',
      ),
      2,
    );
    if (actionCode == 1) {
      await Clipboard.setData(ClipboardData(text: chip.value));
    } else if (actionCode == 2) {
      _remove(chip);
    }
  }

  Widget _rows(Iterable<(String, String, VoidCallback, String?)> rows) {
    final list = rows.toList();
    return Column(
      children: [
        for (final row in list.take(
          _craExact(
            () => rust_cra.craRowsTake(count: list.length),
            list.length < 8 ? list.length : 8,
          ),
        ))
          // Explicit semantics label (mention kind) replaces the
          // visual title node; the tap action moves with it so the
          // row stays one button node (WCAG 4.1.2). minTileHeight
          // guarantees the >=48dp target (2.5.5) and may grow at
          // large text scales instead of clipping (1.4.4).
          if (row.$4 != null)
            Semantics(
              button: true,
              label: row.$4,
              onTap: row.$3,
              child: ExcludeSemantics(
                child: ListTile(
                  dense: true,
                  minTileHeight: 48,
                  title: Text(row.$1),
                  subtitle:
                      _craBool(
                        () => rust_cra.craSubtitleShown(
                          nonempty: row.$2.isNotEmpty,
                        ),
                      )
                      ? Text(row.$2)
                      : null,
                  onTap: row.$3,
                ),
              ),
            )
          else
            ListTile(
              dense: true,
              minTileHeight: 48,
              title: Text(row.$1),
              subtitle:
                  _craBool(
                    () =>
                        rust_cra.craSubtitleShown(nonempty: row.$2.isNotEmpty),
                  )
                  ? Text(row.$2)
                  : null,
              onTap: row.$3,
            ),
      ],
    );
  }
}
