import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../composer/emoji_completion.dart';
import '../composer/reference_completion.dart';
import '../composer/composer_commands.dart';
import '../../src/rust/api/composer_reference_assist.dart' as rust_cra;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _craBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteCra();
    return f();
  }
}

int _craInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteCra();
    return f();
  }
}

bool _craInit = false;
void _noteCra() {
  if (!_craInit) {
    _craInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Chips for references already in the draft, plus @ / : / argument rows.
/// Suggestions come from [completePath] and [completeSlash]; a missing or
/// failed completer leaves the list empty rather than inventing entries.
///
/// Like Desktop's live completion adapter, a lookup waits [debounce] after
/// the last keystroke unless its answer is cached; answers are cached per
/// prefix so typing back over a prefix never asks the gateway again.
class ComposerReferenceAssist extends StatefulWidget {
  const ComposerReferenceAssist({
    super.key,
    required this.controller,
    this.completePath,
    this.completeSlash,
    this.cacheScope,
    this.debounce = const Duration(milliseconds: 60),
  });

  final TextEditingController controller;
  final Future<List<ReferenceSuggestion>> Function(String query)? completePath;
  final Future<ArgumentCompletion> Function(String text)? completeSlash;

  /// Answers belong to one session/gateway: a new scope empties the cache.
  final Object? cacheScope;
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
    if (_craBool(
      () => rust_cra.craScopeChanged(
        changed: oldWidget.cacheScope != widget.cacheScope,
      ),
      () => oldWidget.cacheScope != widget.cacheScope,
    )) {
      _pathCache.clear();
      _slashCache.clear();
    }
    if (_craBool(
      () => rust_cra.craControllerChanged(
        changed: oldWidget.controller != widget.controller,
      ),
      () => oldWidget.controller != widget.controller,
    )) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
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
    while (_craBool(
      () => rust_cra.craCacheEvict(length: cache.length, limit: _cacheLimit),
      () => cache.length > _cacheLimit,
    )) {
      cache.remove(cache.keys.first);
    }
  }

  void _collect({required bool notify}) {
    final value = widget.controller.value;
    final caret = _craInt(
      () => rust_cra.craCaretClamped(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: value.text.length,
      ),
      () => value.selection.isValid
          ? value.selection.extentOffset.clamp(0, value.text.length)
          : value.text.length,
    );
    final at = activeTrigger(value.text, caret, '@');
    final emoji =
        _craBool(
          () => rust_cra.craEmojiTrigger(atPresent: at != null),
          () => at == null,
        )
        ? activeTrigger(value.text, caret, ':')
        : null;
    final line = value.text.substring(0, caret);
    final slash = _argumentQuery(line);
    final shift = _craInt(
      () => rust_cra.craShiftCount(
        lineLen: line.length,
        trimmedLen: line.trimLeft().length,
      ),
      () => line.length - line.trimLeft().length,
    );
    final generation = ++_generation;
    _debounce?.cancel();
    final referencesCode = _craInt(
      () => rust_cra.craReferencesCode(
        atPresent: at != null,
        cachePresent: at != null && _pathCache.containsKey(at.query),
      ),
      () => at == null ? 0 : (_pathCache.containsKey(at.query) ? 1 : 2),
    );
    final references = referencesCode == 0
        ? const <ReferenceSuggestion>[]
        : referencesCode == 1
        ? _pathCache[at!.query]!
        : starterSuggestions(at!.query);
    final emojiHits =
        _craBool(
          () => rust_cra.craEmojiHitsShown(emojiPresent: emoji != null),
          () => emoji != null,
        )
        ? emojiMatches(emoji!.query)
        : const <EmojiHit>[];
    final cachedSlash =
        _craBool(
          () => rust_cra.craSlashLookup(slashPresent: slash != null),
          () => slash != null,
        )
        ? _slashCache[slash!.toLowerCase()]
        : null;
    void apply() {
      _references = references;
      _emoji = emojiHits;
      final code = _craInt(
        () => rust_cra.craArgumentsApplyCode(
          slashPresent: slash != null,
          cachedPresent: cachedSlash != null,
          lineEq: _argumentLine == slash,
        ),
        () => slash == null
            ? 0
            : cachedSlash != null
            ? 1
            : _argumentLine != slash
            ? 2
            : 3,
      );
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

    if (_craBool(() => rust_cra.craNotify(notify: notify), () => notify)) {
      setState(apply);
    } else {
      apply();
    }
    final complete = widget.completePath;
    final needPath = _craBool(
      () => rust_cra.craNeedPath(
        atPresent: at != null,
        completePresent: complete != null,
        cacheContains: at != null && _pathCache.containsKey(at.query),
      ),
      () => at != null && complete != null && !_pathCache.containsKey(at.query),
    );
    final slashComplete = widget.completeSlash;
    final needSlash = _craBool(
      () => rust_cra.craNeedSlash(
        slashPresent: slash != null,
        completePresent: slashComplete != null,
        cachedPresent: cachedSlash != null,
      ),
      () => slash != null && slashComplete != null && cachedSlash == null,
    );
    if (!_craBool(
      () => rust_cra.craNeedAny(needPath: needPath, needSlash: needSlash),
      () => needPath || needSlash,
    )) {
      return;
    }
    void run() {
      if (!_craBool(
        () => rust_cra.craRunProceed(
          mounted: mounted,
          generationEq: generation == _generation,
        ),
        () => mounted && generation == _generation,
      )) {
        return;
      }
      if (needPath) {
        complete!(at!.query).then(
          (rows) {
            _remember(_pathCache, at.query, rows);
            if (!_craBool(
              () => rust_cra.craRunProceed(
                mounted: mounted,
                generationEq: generation == _generation,
              ),
              () => mounted && generation == _generation,
            )) {
              return;
            }
            setState(() {
              _references =
                  _craInt(
                        () => rust_cra.craPathRowsCode(rowsEmpty: rows.isEmpty),
                        () => rows.isEmpty ? 0 : 1,
                      ) ==
                      0
                  ? starterSuggestions(at.query)
                  : rows;
            });
          },
          onError: (_) {
            if (!_craBool(
              () => rust_cra.craRunProceed(
                mounted: mounted,
                generationEq: generation == _generation,
              ),
              () => mounted && generation == _generation,
            )) {
              return;
            }
            setState(
              () => _references =
                  _craInt(() => rust_cra.craPathErrorCode(), () => 0) == 0
                  ? starterSuggestions(at.query)
                  : _references,
            );
          },
        );
      }
      if (needSlash) {
        slashComplete!(slash!).then(
          (answer) {
            _remember(_slashCache, slash.toLowerCase(), answer);
            if (!_craBool(
              () => rust_cra.craRunProceed(
                mounted: mounted,
                generationEq: generation == _generation,
              ),
              () => mounted && generation == _generation,
            )) {
              return;
            }
            setState(() {
              _arguments = answer;
              _argumentLine = slash;
              _argumentShift = shift;
            });
          },
          onError: (_) {
            if (!_craBool(
              () => rust_cra.craRunProceed(
                mounted: mounted,
                generationEq: generation == _generation,
              ),
              () => mounted && generation == _generation,
            )) {
              return;
            }
            setState(
              () => _arguments =
                  _craInt(() => rust_cra.craSlashErrorCode(), () => 0) == 0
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
    final added = _craInt(
      () => rust_cra.craAddedCount(
        nextLen: next.length,
        textLen: text.length,
        end: end,
        start: start,
      ),
      () => next.length - (text.length - (end - start)),
    );
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: _craInt(
          () => rust_cra.craClampCount(
            value: start + added,
            low: 0,
            high: next.length,
          ),
          () => (start + added).clamp(0, next.length),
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
      () =>
          trimmed.startsWith('/') &&
          trimmed.contains(' ') &&
          !trimmed.contains('\n'),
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
      () =>
          chips.isEmpty &&
          _references.isEmpty &&
          _emoji.isEmpty &&
          arguments.isEmpty,
    )) {
      return const SizedBox.shrink();
    }
    final value = widget.controller.value;
    final caret = _craInt(
      () => rust_cra.craBuildCaret(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: value.text.length,
      ),
      () => value.selection.isValid
          ? value.selection.extentOffset
          : value.text.length,
    );
    final at = activeTrigger(value.text, caret, '@');
    final emoji =
        _craBool(
          () => rust_cra.craEmojiTrigger(atPresent: at != null),
          () => at == null,
        )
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
            () => chips.isNotEmpty,
          ))
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final chip in chips)
                  InputChip(
                    label: Text(chip.raw, overflow: TextOverflow.ellipsis),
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
            () => _references.isNotEmpty && at != null,
          ))
            _rows(
              _references.map(
                (row) => (
                  row.label,
                  row.meta,
                  () => _apply(at!.start, at.end, row.insert),
                ),
              ),
            ),
          if (_craBool(
            () => rust_cra.craEmojiShown(
              nonempty: _emoji.isNotEmpty,
              emojiPresent: emoji != null,
            ),
            () => _emoji.isNotEmpty && emoji != null,
          ))
            _rows(
              _emoji.map(
                (row) => (
                  '${row.character} :${row.code}',
                  '',
                  () => _apply(emoji!.start, emoji.end, row.character),
                ),
              ),
            ),
          if (_craBool(
            () => rust_cra.craArgumentsShown(nonempty: arguments.isNotEmpty),
            () => arguments.isNotEmpty,
          ))
            _rows(
              arguments.map(
                (row) => (
                  row.label,
                  _craBool(
                        () => rust_cra.craArgumentMetaShown(
                          labelEqText: row.label == row.text,
                        ),
                        () => row.label != row.text,
                      )
                      ? row.text
                      : '',
                  () => _replaceArgument(row),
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
    final caret = _craInt(
      () => rust_cra.craCaretClamped(
        valid: value.selection.isValid,
        extent: value.selection.extentOffset,
        length: text.length,
      ),
      () => value.selection.isValid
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
      () => end == caret && text.substring(start, end) == _argumentLine,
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
              title: Text(l10n.composer_reference_copy),
              onTap: () => Navigator.pop(context, 'copy'),
            ),
            ListTile(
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
      () => action == 'copy'
          ? 1
          : action == 'remove'
          ? 2
          : 0,
    );
    if (actionCode == 1) {
      await Clipboard.setData(ClipboardData(text: chip.value));
    } else if (actionCode == 2) {
      _remove(chip);
    }
  }

  Widget _rows(Iterable<(String, String, VoidCallback)> rows) {
    final list = rows.toList();
    return Column(
      children: [
        for (final row in list.take(
          _craInt(
            () => rust_cra.craRowsTake(count: list.length),
            () => list.length < 8 ? list.length : 8,
          ),
        ))
          ListTile(
            dense: true,
            title: Text(row.$1),
            subtitle:
                _craBool(
                  () => rust_cra.craSubtitleShown(nonempty: row.$2.isNotEmpty),
                  () => row.$2.isNotEmpty,
                )
                ? Text(row.$2)
                : null,
            onTap: row.$3,
          ),
      ],
    );
  }
}
