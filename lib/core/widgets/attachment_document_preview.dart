import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hermes_android/core/l10n/l10n.dart';

import '../services/attachment_document_service.dart';
import '../../src/rust/api/attachment_document_preview.dart' as rust_adp;

export '../services/attachment_document_service.dart' show attachmentIsDocument;

/// Rust decision code, or the identical Dart fallback (computed
/// from the same guarded locals) when the native library is
/// unavailable or Rust declines with a negative code.
final class _AdpPlanError extends StateError {
  _AdpPlanError(super.message);
}

int _adpCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _AdpPlanError('_adpCode plan failed: $e');
  }
  if (code < 0) throw _AdpPlanError('_adpCode plan decline: $code');
  return code;
}

typedef AttachmentDocumentLoader =
    Future<AttachmentDocumentPreviewData> Function(
      Uint8List bytes,
      String extension,
    );

/// Bounded, offline, selectable Office text; never a layout/active-content
/// renderer. The owning dialog retains Save/Share for the original bytes.
class AttachmentDocumentPreview extends StatefulWidget {
  const AttachmentDocumentPreview({
    super.key,
    required this.bytes,
    required this.extension,
    this.filename,
    this.loader = AttachmentDocumentService.preview,
  });

  final Uint8List bytes;
  final String extension;

  /// Display name for semantics labels only; null keeps the generic
  /// localized labels. Never used to fetch or parse anything.
  final String? filename;
  @visibleForTesting
  final AttachmentDocumentLoader loader;

  @override
  State<AttachmentDocumentPreview> createState() =>
      _AttachmentDocumentPreviewState();
}

class _AttachmentDocumentPreviewState extends State<AttachmentDocumentPreview> {
  AttachmentDocumentPreviewData? _content;
  var _generation = 0;
  var _running = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant AttachmentDocumentPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameBytes = identical(oldWidget.bytes, widget.bytes);
    final sameExtension = sameBytes && oldWidget.extension == widget.extension;
    final sameLoader = sameExtension && oldWidget.loader == widget.loader;
    final running = _running;
    int fallback() =>
        sameBytes && sameExtension && sameLoader ? 0 : (running ? 1 : 2);
    final code = _adpCode(
      () => rust_adp
          .adpUpdateCode(
            sameBytes: sameBytes,
            sameExtension: sameExtension,
            sameLoader: sameLoader,
            running: running,
          )
          .toInt(),
    );
    final resolved = switch (code) {
      0 || 1 || 2 => code,
      _ => fallback(),
    };
    if (resolved == 0) return;
    _generation++;
    _content = null;
    // Coalesce rapid replacements rather than spawning parallel parsers. The
    // old worker is bounded; only the newest pending input will be started.
    if (resolved == 2) unawaited(_load());
  }

  Future<void> _load() async {
    final entryRunning = _running;
    final entryMounted = mounted;
    int entryFallback() => !entryRunning && entryMounted ? 1 : 0;
    final entryCode = _adpCode(
      () => rust_adp
          .adpLoadGateCode(
            modeCode: 0,
            running: entryRunning,
            mounted: entryMounted,
            generationMatches: false,
          )
          .toInt(),
    );
    final entry = switch (entryCode) {
      0 || 1 => entryCode,
      _ => entryFallback(),
    };
    if (entry == 0) return;
    _running = true;
    final generation = _generation;
    final bytes = widget.bytes;
    final extension = widget.extension;
    final loader = widget.loader;
    AttachmentDocumentPreviewData result;
    try {
      result = await loader(bytes, extension);
    } catch (_) {
      result = const AttachmentDocumentPreviewData.failed();
    }
    final doneMounted = mounted;
    final generationMatches = doneMounted && generation == _generation;
    int doneFallback() => !doneMounted ? 0 : (generationMatches ? 2 : 1);
    final doneCode = _adpCode(
      () => rust_adp
          .adpLoadGateCode(
            modeCode: 1,
            running: _running,
            mounted: doneMounted,
            generationMatches: generationMatches,
          )
          .toInt(),
    );
    final done = switch (doneCode) {
      0 || 1 || 2 => doneCode,
      _ => doneFallback(),
    };
    if (done == 0) return;
    _running = false;
    if (done == 1) {
      unawaited(_load());
      return;
    }
    setState(() => _content = result);
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  String _withFilename(String base) {
    final filename = widget.filename;
    return filename == null || filename.isEmpty ? base : '$base · $filename';
  }

  @override
  Widget build(BuildContext context) {
    final content = _content;
    final hasContent = content != null;
    final failed = hasContent && content.failed;
    final isEmpty = hasContent && !content.failed && content.isEmpty;
    int bodyFallback() => !hasContent ? 0 : (failed ? 1 : (isEmpty ? 2 : 3));
    final bodyCode = _adpCode(
      () => rust_adp
          .adpBodyCode(hasContent: hasContent, failed: failed, isEmpty: isEmpty)
          .toInt(),
    );
    final body = switch (bodyCode) {
      0 || 1 || 2 || 3 => bodyCode,
      _ => bodyFallback(),
    };
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            l10n.attachment_document_text_notice,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        if (content?.truncated ?? false)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Text(l10n.attachment_text_truncated),
          ),
        Expanded(
          child: body == 0
              ? Center(
                  child: Semantics(
                    label: l10n.attachment_loading,
                    child: const CircularProgressIndicator(),
                  ),
                )
              : body == 1 || body == 2
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      label: _withFilename(
                        body == 1
                            ? l10n.attachment_document_failed
                            : l10n.attachment_document_empty,
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          body == 1
                              ? l10n.attachment_document_failed
                              : l10n.attachment_document_empty,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurface),
                        ),
                      ),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  // Label konteks filename TANPA ExcludeSemantics:
                  // seleksi/copy SelectableText tetap utuh (pola
                  // diagnostics). Filename null = polos lama persis.
                  child: widget.filename == null || widget.filename!.isEmpty
                      ? SelectableText(
                          content!.text,
                          key: const Key('attachment-document-preview'),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontFamily: 'monospace',
                                color: scheme.onSurface,
                              ),
                        )
                      : Semantics(
                          container: true,
                          label: widget.filename,
                          child: SelectableText(
                            content!.text,
                            key: const Key('attachment-document-preview'),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontFamily: 'monospace',
                                  color: scheme.onSurface,
                                ),
                          ),
                        ),
                ),
        ),
      ],
    );
  }
}
