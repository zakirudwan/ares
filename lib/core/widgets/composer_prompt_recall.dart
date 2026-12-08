import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../src/rust/api/clipboard_recall.dart' as rust_recall;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustRecallInitStarted = false;

void _rustRecallInit() {
  if (!_rustRecallInitStarted) {
    _rustRecallInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// An editor-local snapshot of the visible session's sent prompts. Never
/// submits a turn. Editing, selecting text or moving the caret ends browsing.
class ComposerPromptRecall {
  List<String> _prompts = const [];
  int _position = 0;
  bool _applying = false;

  void editorChanged() {
    if (!_applying) _prompts = const [];
  }

  KeyEventResult handle(
    KeyEvent event,
    TextEditingController editor,
    Iterable<String> Function() history,
  ) {
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if ((!up && event.logicalKey != LogicalKeyboardKey.arrowDown) ||
        event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed ||
        !editor.selection.isCollapsed ||
        !editor.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (_prompts.isEmpty) {
      if (!up || editor.text.isNotEmpty) return KeyEventResult.ignored;
      final all = history().toList();
      try {
        final kept = rust_recall.recallHistoryIndices(prompts: all);
        _prompts = (kept.length == 1 && kept[0] == -1)
            ? all.where((s) => s.trim().isNotEmpty).toList()
            : [for (final i in kept) all[i]];
      } catch (_) {
        _rustRecallInit();
        _prompts = all.where((s) => s.trim().isNotEmpty).toList();
      }
      if (_prompts.isEmpty) return KeyEventResult.ignored;
      _position = _prompts.length;
    }
    String text;
    bool clearAfter;
    try {
      final step = rust_recall.recallStepPlan(
        up: up,
        position: _position,
        count: _prompts.length,
      );
      _position = step[0];
      text = step[1] >= 0 ? _prompts[step[1]] : '';
      clearAfter = step[2] == 1;
    } catch (_) {
      _rustRecallInit();
      _position = (_position + (up ? -1 : 1)).clamp(0, _prompts.length);
      text = _position < _prompts.length ? _prompts[_position] : '';
      clearAfter = _position == _prompts.length;
    }
    _applying = true;
    try {
      editor.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } finally {
      _applying = false;
    }
    if (clearAfter) _prompts = const [];
    return KeyEventResult.handled;
  }
}
