import 'package:flutter/services.dart';

import '../../src/rust/api/tap_paste.dart' as rust_paste;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustPasteInitStarted = false;

void _noteRustPasteFailure() {
  if (!_rustPasteInitStarted) {
    _rustPasteInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Match the Desktop composer's strict UTF-16 character threshold.
const largePasteAttachmentThreshold = 3000;

/// A committed bulk insertion at the editor's current selection. Android IME
/// clipboard buttons deliver editing updates rather than a separate paste event.
/// Programmatic controller changes do not pass through input formatters.
class LargePasteEdit {
  final String text;
  final TextEditingValue insertedValue;
  final TextEditingValue withoutPaste;

  const LargePasteEdit._(this.text, this.insertedValue, this.withoutPaste);

  static LargePasteEdit? detect(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    try {
      final selection = oldValue.selection;
      final sane =
          selection.start >= 0 && selection.start <= selection.end &&
          selection.end <= oldValue.text.length;
      final prefix = sane ? oldValue.text.substring(0, selection.start) : '';
      final suffix = sane ? oldValue.text.substring(selection.end) : '';
      final length = rust_paste.largePastePlan(
        oldComposingCollapsed: oldValue.composing.isCollapsed,
        newComposingCollapsed: newValue.composing.isCollapsed,
        selectionValid: selection.isValid,
        selectionStart: selection.start,
        selectionEnd: selection.end,
        oldLength: oldValue.text.length,
        newLength: newValue.text.length,
        prefixMatches: sane && newValue.text.startsWith(prefix),
        suffixMatches: sane && newValue.text.endsWith(suffix),
        newSelectionCollapsed: newValue.selection.isCollapsed,
        newExtentOffset: newValue.selection.extentOffset,
      );
      if (length >= 0) {
        return LargePasteEdit._(
          newValue.text.substring(prefix.length, prefix.length + length),
          newValue,
          TextEditingValue(
            text: '$prefix$suffix',
            selection: TextSelection.collapsed(offset: prefix.length),
          ),
        );
      }
      if (length == -1) return null;
    } catch (_) {
      _noteRustPasteFailure();
    }
    return _dartDetect(oldValue, newValue);
  }

  static LargePasteEdit? _dartDetect(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!oldValue.composing.isCollapsed || !newValue.composing.isCollapsed) {
      return null;
    }
    final selection = oldValue.selection;
    if (!selection.isValid || selection.end > oldValue.text.length) return null;
    final prefix = oldValue.text.substring(0, selection.start);
    final suffix = oldValue.text.substring(selection.end);
    final length = newValue.text.length - prefix.length - suffix.length;
    if (length <= largePasteAttachmentThreshold ||
        !newValue.text.startsWith(prefix) ||
        !newValue.text.endsWith(suffix) ||
        !newValue.selection.isCollapsed ||
        newValue.selection.extentOffset != prefix.length + length) {
      return null;
    }
    return LargePasteEdit._(
      newValue.text.substring(prefix.length, prefix.length + length),
      newValue,
      TextEditingValue(
        text: '$prefix$suffix',
        selection: TextSelection.collapsed(offset: prefix.length),
      ),
    );
  }
}

/// Observe paste-sized edits without discarding any text before cache I/O has
/// succeeded. The consumer owns async preparation and edit-revision fencing.
class LargePasteFormatter extends TextInputFormatter {
  final void Function(LargePasteEdit) onLargePaste;

  LargePasteFormatter({required this.onLargePaste});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final edit = LargePasteEdit.detect(oldValue, newValue);
    if (edit != null) onLargePaste(edit);
    return newValue;
  }
}
