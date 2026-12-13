import 'package:flutter/material.dart';

import '../../src/rust/api/session_name_dialog.dart' as rust_snd;
import '../l10n/l10n.dart';

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
final class _SndPlanError extends StateError {
  _SndPlanError(super.message);
}

int _sndCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _SndPlanError('_sndCode plan failed: $e');
  }
  if (code < 0) throw _SndPlanError('_sndCode plan decline: $code');
  return code;
}

/// Asks for a non-empty conversation name without owning a controller outside
/// the dialog route's lifetime.
Future<String?> showSessionNameDialog({
  required BuildContext context,
  required String title,
  required String initialValue,
  required String actionLabel,
}) async {
  var draft = initialValue;
  final result = await showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        void submit() {
          // Trim stays Dart; only the trimmed-empty flag crosses.
          // Whitespace-only draft is empty here: submit is a no-op.
          switch (_sndCode(
            () => rust_snd
                .sndSubmitCode(trimmedEmpty: draft.trim().isEmpty)
                .toInt(),
          )) {
            case 1:
              Navigator.pop(dialogContext, draft.trim());
            case 0:
              break;
            default:
              if (draft.trim().isNotEmpty) {
                Navigator.pop(dialogContext, draft.trim());
              }
          }
        }

        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: initialValue,
            autofocus: true,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (value) => setDialogState(() => draft = value),
            onFieldSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: switch (_sndCode(
                () => rust_snd
                    .sndSubmitCode(trimmedEmpty: draft.trim().isEmpty)
                    .toInt(),
              )) {
                1 => submit,
                0 => null,
                _ => draft.trim().isEmpty ? null : submit,
              },
              child: Text(actionLabel),
            ),
          ],
        );
      },
    ),
  );
  return result;
}
