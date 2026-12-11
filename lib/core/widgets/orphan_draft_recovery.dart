import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/chat_presentation_state.dart';
import '../services/composer_draft_store.dart';
import '../services/connection_manager.dart';
import '../../src/rust/api/orphan_draft_recovery.dart' as rust_odr;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustOdrInitStarted = false;

void _noteRustOdrFailure() {
  if (!_rustOdrInitStarted) {
    _rustOdrInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback (computed
/// from the same guarded locals) when the native library is
/// unavailable or Rust declines with a negative code.
int _odrCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustOdrFailure();
    return fallback();
  }
}

/// An explicit copy into a fresh, untouched composer. Never deletes a source
/// or sends text. Fetches metadata for the chosen ID only, not the whole list.
class OrphanDraftRecovery extends StatefulWidget {
  const OrphanDraftRecovery({
    super.key,
    required this.writer,
    required this.editor,
    required this.lookup,
    required this.isCurrent,
  });
  final ComposerDraftWriter writer;
  final TextEditingController editor;
  final Future<Map<String, dynamic>> Function(String) lookup;
  final bool Function() isCurrent;

  @override
  State<OrphanDraftRecovery> createState() => _OrphanDraftRecoveryState();
}

class _OrphanDraftRecoveryState extends State<OrphanDraftRecovery> {
  List<String> _sources = const [];
  (int, int)? _opened, _undo;
  bool _checking = false;
  bool get _current =>
      mounted &&
      widget.writer.isCurrent &&
      widget.isCurrent() &&
      ModalRoute.of(context)?.isCurrent != false;

  @override
  void initState() {
    super.initState();
    // The departing route's close checkpoint is queued during finalization
    // of this frame, after the replacement composer has already mounted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    try {
      final sources = await ComposerDraftStore.recoveryCandidates(
        widget.writer.draftHandle,
      );
      if (mounted && widget.writer.isCurrent && widget.isCurrent()) {
        setState(() => _sources = sources);
      }
    } on Object {
      // Storage unavailable; do not infer absence or change any draft.
    }
  }

  Future<void> _recover(String source) async {
    final writer = widget.writer;
    final started = _opened;
    bool gate(int modeCode, bool checking, bool sourceKnown) {
      final current = _current;
      final confirmedEmpty = current && writer.hasConfirmedEmptyDraft;
      final revisionMatches = confirmedEmpty && writer.revision == started;
      final textEmpty = widget.editor.text.isEmpty;
      int fallback() =>
          (current && confirmedEmpty && revisionMatches && textEmpty) &&
              (modeCode == 1 || (!checking && sourceKnown))
          ? 1
          : 0;
      final code = _odrCode(
        () => rust_odr
            .odrRecoverGateCode(
              modeCode: modeCode,
              current: current,
              confirmedEmpty: confirmedEmpty,
              revisionMatches: revisionMatches,
              textEmpty: textEmpty,
              checking: checking,
              sourceKnown: sourceKnown,
            )
            .toInt(),
        fallback,
      );
      return switch (code) {
        1 => true,
        0 => false,
        _ => fallback() == 1,
      };
    }

    bool eligible() => gate(1, false, false);
    if (!gate(0, _checking, _sources.contains(source))) return;
    final l10n = context.sharedL10n;
    setState(() => _checking = true);
    try {
      if (!ComposerDraftStore.isLocalKey(source)) {
        // A source ID is an identifier, never a relative URL/path.
        if (source.trim() != source ||
            source.isEmpty ||
            source == '.' ||
            source == '..' ||
            RegExp(r'[/\\%?#\x00-\x1f\x7f]').hasMatch(source)) {
          throw const FormatException();
        }
        try {
          final row = await widget.lookup(source);
          if (!eligible()) return;
          if (row['id'] != source) throw const FormatException();
          _notice(l10n.draft_session_exists);
          return;
        } on SessionNotFoundException catch (error) {
          if (error.sessionId != source) rethrow;
        }
      }
      if (!eligible()) return;
      final text = await ComposerDraftStore.recoveryText(
        writer.draftHandle,
        source,
      );
      if (!eligible()) return;
      if (text == null) throw const ComposerDraftReadException();
      widget.editor.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _undo = writer.revision;
      unawaited(writer.flush());
    } catch (_) {
      if (eligible()) _notice(l10n.draft_recovery_unavailable);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _undoCopy((int, int) expected, String text) async {
    final writer = widget.writer;
    bool gate(int modeCode, bool leaseOwned) {
      final current = _current;
      final revisionMatches = current && writer.revision == expected;
      final undoMatches = revisionMatches && _undo == expected;
      final textMatches = undoMatches && widget.editor.text == text;
      int fallback() =>
          current &&
              revisionMatches &&
              undoMatches &&
              textMatches &&
              (modeCode == 0 || leaseOwned)
          ? 1
          : 0;
      final code = _odrCode(
        () => rust_odr
            .odrUndoGateCode(
              modeCode: modeCode,
              current: current,
              revisionMatches: revisionMatches,
              undoMatches: undoMatches,
              textMatches: textMatches,
              leaseOwned: leaseOwned,
            )
            .toInt(),
        fallback,
      );
      return switch (code) {
        1 => true,
        0 => false,
        _ => fallback() == 1,
      };
    }

    if (!gate(0, false)) return;
    final leaseOwned = await writer.draftHandle.ownsLease();
    if (!leaseOwned || !gate(1, leaseOwned)) return;
    _undo = null;
    widget.editor.clear();
    unawaited(writer.flush());
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: widget.editor,
    builder: (context, value, _) {
      final l = context.sharedL10n;
      final hasUndo = _undo != null;
      final undoRevisionMatches = hasUndo && _undo == widget.writer.revision;
      final textEmpty = value.text.isEmpty;
      final sourcesEmpty = _sources.isEmpty;
      final writerCurrent = (sourcesEmpty || !textEmpty)
          ? false
          : widget.writer.isCurrent;
      final callbackCurrent = writerCurrent ? widget.isCurrent() : false;
      int buildFallback() => hasUndo && undoRevisionMatches && !textEmpty
          ? 0
          : (sourcesEmpty || !textEmpty || !writerCurrent || !callbackCurrent)
          ? 1
          : (_checking ? 2 : 3);
      final buildCode = _odrCode(
        () => rust_odr
            .odrBuildCode(
              hasUndo: hasUndo,
              undoRevisionMatches: undoRevisionMatches,
              textEmpty: textEmpty,
              sourcesEmpty: sourcesEmpty,
              writerCurrent: writerCurrent,
              callbackCurrent: callbackCurrent,
              checking: _checking,
            )
            .toInt(),
        buildFallback,
      );
      final resolvedBuildCode = switch (buildCode) {
        0 || 1 || 2 || 3 => buildCode,
        _ => buildFallback(),
      };
      if (resolvedBuildCode == 0) {
        final revision = _undo!;
        return TextButton.icon(
          onPressed: () => _undoCopy(revision, value.text),
          icon: const Icon(Icons.undo),
          label: Text(l.undo_draft_recovery),
        );
      }
      if (resolvedBuildCode == 1) {
        return const SizedBox.shrink();
      }
      return PopupMenuButton<String>(
        tooltip: l.recover_text_draft,
        enabled: resolvedBuildCode == 3,
        onOpened: () => _opened = widget.writer.revision,
        onSelected: _recover,
        itemBuilder: (_) => [
          for (final id in widget.isCurrent() ? _sources : const <String>[])
            PopupMenuItem(
              value: id,
              child: Text(
                ComposerDraftStore.isLocalKey(id)
                    ? '${l.new_chat} · ${id.substring(id.length - 8)}'
                    : id,
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(l.recover_text_draft),
        ),
      );
    },
  );
}
