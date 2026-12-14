import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../src/rust/api/clipboard_recall.dart' as rust_recall;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class PromptRecallPlanError extends StateError {
  PromptRecallPlanError(super.message);
}

T _recallPlan<T>(T Function() call) {
  try {
    return call();
  } on PromptRecallPlanError {
    rethrow;
  } catch (err) {
    throw PromptRecallPlanError('plan failed: $err');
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
    var loaded = _prompts;
    var position = _position;
    if (_prompts.isEmpty) {
      if (!up || editor.text.isNotEmpty) return KeyEventResult.ignored;
      final all = history().toList();
      final kept = _recallPlan(
        () => rust_recall.recallHistoryIndices(prompts: all),
      );
      final wantIndices = [
        for (var i = 0; i < all.length; i++)
          if (all[i].trim().isNotEmpty) i,
      ];
      // Decline sah: non-ASCII prompt keeps Dart trim filtering.
      if (kept.length == 1 && kept[0] == -1) {
        if (all.every((s) => s.codeUnits.every((unit) => unit <= 127))) {
          throw PromptRecallPlanError('recall declined plain input');
        }
        loaded = [for (final i in wantIndices) all[i]];
      } else {
        if (kept.length != wantIndices.length ||
            kept.asMap().entries.any((e) => e.value != wantIndices[e.key])) {
          throw PromptRecallPlanError('recall indices mismatch: $kept');
        }
        loaded = [for (final i in kept) all[i]];
      }
      if (loaded.isEmpty) return KeyEventResult.ignored;
      position = loaded.length;
    }
    final wantPosition = (position + (up ? -1 : 1)).clamp(0, loaded.length);
    final step = _recallPlan(
      () => rust_recall.recallStepPlan(
        up: up,
        position: position,
        count: loaded.length,
      ),
    );
    // Validate exact before mutating position/editor.
    if (step.length != 3 ||
        step[0] != wantPosition ||
        step[1] != (wantPosition < loaded.length ? wantPosition : -1) ||
        step[2] != (wantPosition == loaded.length ? 1 : 0)) {
      throw PromptRecallPlanError('recall step mismatch: $step');
    }
    // Step validated exact; only now commit loaded prompts/position.
    _prompts = loaded;
    _position = step[0];
    final text = step[1] >= 0 ? _prompts[step[1]] : '';
    final clearAfter = step[2] == 1;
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
