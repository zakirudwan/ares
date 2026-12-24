import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hermes_android/core/l10n/l10n.dart';

import '../render/render_scope.dart';
import '../parked_automotive.dart';
import '../services/attachment_controller.dart';
import '../services/attachment_pdf_service.dart';
import '../services/attachment_video_service.dart'
    show attachmentVideoPreviewSupported;
import '../utils/attachment_types.dart';
import 'attachment_document_preview.dart';
import 'attachment_video_preview.dart';
import 'attachment_audio_preview.dart';
import 'hermes_system_ui.dart';
import 'markdown_file_preview.dart';
import '../../src/rust/api/attachment_preview_dialog.dart' as rust_apd;
export '../utils/attachment_types.dart' show attachmentIsImage;

final class _ApdPlanError extends StateError {
  _ApdPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _apdBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _ApdPlanError('attachment_preview_dialog.dart plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _apdCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _ApdPlanError('attachment_preview_dialog.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _ApdPlanError(
      'attachment_preview_dialog.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count validated non-negative; decline/negative throws.
int _apdCount(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _ApdPlanError('attachment_preview_dialog.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0) {
    throw _ApdPlanError(
      'attachment_preview_dialog.dart plan decline/negative: $code',
    );
  }
  return code;
}

bool attachmentIsText(String extension) => const {
  'txt',
  'md',
  'markdown',
  'json',
  'csv',
  'tsv',
  'log',
  'yaml',
  'yml',
  'xml',
  'svg',
  'html',
  'htm',
  'css',
  'js',
  'ts',
  'dart',
  'py',
  'sh',
  'sql',
  'ini',
  'toml',
  'conf',
  'config',
  'rst',
  'tex',
  'c',
  'h',
  'cpp',
  'rs',
  'java',
  'kt',
  'go',
  'rb',
}.contains(extension.toLowerCase());

/// Bounded UTF-8 detection before choosing the plain or Markdown viewer.
class AttachmentTextContent {
  static const maxBytes = 64 * 1024;
  final String? text;
  final bool truncated;
  AttachmentTextContent(Uint8List bytes)
    : truncated = _apdBool(
        () => rust_apd.apdTextTruncated(len: bytes.length, maxBytes: maxBytes),
      ),
      text = _decode(bytes);

  static String? _decode(Uint8List bytes) {
    final prefixLen = _apdCount(
      () => rust_apd.apdTextPrefixLen(len: bytes.length, maxBytes: maxBytes),
    );
    if (prefixLen > bytes.length || prefixLen > maxBytes) {
      throw _ApdPlanError(
        'attachment_preview_dialog.dart prefixLen out-of-range: $prefixLen',
      );
    }
    final prefix = Uint8List.sublistView(bytes, 0, prefixLen);
    var controls = 0;
    var hasNul = false;
    for (final byte in prefix) {
      if (byte == 0) hasNul = true;
      if (byte < 32 && byte != 9 && byte != 10 && byte != 13) controls++;
    }
    final reject = _apdBool(
      () => rust_apd.apdTextReject(
        hasNul: hasNul,
        controls: controls,
        prefixLen: prefix.length,
      ),
    );
    if (reject) {
      return null;
    }
    return utf8.decode(prefix, allowMalformed: true);
  }
}

String? attachmentFeedbackText(
  BuildContext context,
  AttachmentFeedback? feedback,
) {
  final code = _apdCode(
    () => rust_apd.apdFeedbackCode(
      tooLarge: feedback == AttachmentFeedback.downloadedTooLarge,
      overPhoneLimit: feedback == AttachmentFeedback.overPhoneLimit,
      downloadFailed: feedback == AttachmentFeedback.downloadFailed,
      saved: feedback == AttachmentFeedback.saved,
      saveCancelled: feedback == AttachmentFeedback.saveCancelled,
      saveFailed: feedback == AttachmentFeedback.saveFailed,
      shareFailed: feedback == AttachmentFeedback.shareFailed,
    ),
    7,
  );
  return switch (code) {
    0 => context.l10n.attachment_preview_too_large,
    1 => context.l10n.attachment_over_phone_limit,
    2 => context.l10n.attachment_download_failed,
    3 => context.l10n.attachment_saved,
    4 => context.l10n.attachment_save_cancelled,
    5 => context.l10n.attachment_save_failed,
    6 => context.l10n.attachment_share_failed,
    _ => null,
  };
}

/// Shared by the timeline and the popup, so Save/Share are single-flight even
/// when one surface is obscured by the other. A picker cancellation is not a
/// successful save. No file I/O is performed by rendering this widget.
class AttachmentActions extends StatelessWidget {
  const AttachmentActions({
    super.key,
    required this.controller,
    this.card = false,
  });
  final AttachmentController controller;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final active = controller.active;
    final acting = controller.acting;
    final enabled = _apdBool(
      () => rust_apd.apdActionsEnabled(active: active, acting: acting),
    );
    final l10n = context.l10n;
    void save() => unawaited(
      controller.save(
        dialogTitle: l10n.save_2(controller.ref.filename),
        isOwnerCurrent: () => context.mounted,
      ),
    );
    void share() =>
        unawaited(controller.share(isOwnerCurrent: () => context.mounted));
    final layout = _apdCode(() => rust_apd.apdActionsCode(card: card), 1);
    if (layout == 1) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            button: true,
            enabled: enabled,
            label: '${l10n.download} · ${controller.ref.filename}',
            onTap: enabled ? save : null,
            child: ExcludeSemantics(
              child: IconButton(
                key: Key('media-card-download-${controller.ref.path}'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: l10n.download,
                icon: const Icon(Icons.download_outlined),
                onPressed: enabled ? save : null,
              ),
            ),
          ),
          Semantics(
            container: true,
            button: true,
            enabled: enabled,
            label: '${l10n.attachment_share} · ${controller.ref.filename}',
            onTap: enabled ? share : null,
            child: ExcludeSemantics(
              child: IconButton(
                key: Key('media-card-share-${controller.ref.path}'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: l10n.attachment_share,
                icon: const Icon(Icons.share_outlined),
                onPressed: enabled ? share : null,
              ),
            ),
          ),
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          key: const Key('attachment-preview-share'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: enabled ? share : null,
          icon: const Icon(Icons.share_outlined),
          label: Text(l10n.attachment_share),
        ),
        FilledButton.icon(
          key: const Key('attachment-preview-save'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: enabled ? save : null,
          icon: _apdCode(() => rust_apd.apdSaveIconCode(acting: acting), 1) == 1
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: l10n.loading,
                  ),
                )
              : const Icon(Icons.download_outlined),
          label: Text(l10n.download),
        ),
      ],
    );
  }
}

/// Return the exact route to its owner so reference replacement can remove
/// only this popup, never a different route (e.g. a native picker above it).
/// The preview route for [controller]. The chat the card sits in (its
/// [RenderScope]) is read here, before the route leaves that subtree, so a
/// video remembers its position and speed for that chat only.
DialogRoute<void> attachmentPreviewRoute({
  required BuildContext context,
  required AttachmentController controller,
  ValueListenable<bool>? ownerValidity,
}) {
  final chat = RenderScope.maybeOf(context)?.chatKey;
  // The dialog (and any audio/video staging from its bytes) pins the
  // retained bytes for exactly the route's lifetime.
  controller.pinBytes();
  final route = DialogRoute<void>(
    context: context,
    builder: (_) =>
        _apdCode(() => rust_apd.apdRouteCode(active: controller.active), 1) == 1
        ? AttachmentPreviewDialog(
            controller: controller,
            playbackScope: chat,
            ownerValidity: ownerValidity,
          )
        : const SizedBox.shrink(),
  );
  unawaited(route.popped.then((_) => controller.unpinBytes()));
  return route;
}

class AttachmentPreviewDialog extends StatelessWidget {
  const AttachmentPreviewDialog({
    super.key,
    required this.controller,
    this.playbackScope,
    this.ownerValidity,
  });
  final AttachmentController controller;
  final ValueListenable<bool>? ownerValidity;

  /// The chat a video remembers its position and speed for, if any.
  final String? playbackScope;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final image = attachmentIsImage(controller.ref.extension);
      final scheme = Theme.of(context).colorScheme;
      final feedback = attachmentFeedbackText(context, controller.feedback);
      // Preserve the existing cinema exception for images. Text, PDF and
      // unsupported types use the active application palette throughout.
      final foreground = image ? Colors.white : scheme.onSurface;
      return HermesSystemUi(
        cinema: _apdBool(() => rust_apd.apdCinema(image: image)),
        child: Dialog.fullscreen(
          key: const Key('attachment-preview-dialog'),
          backgroundColor: image ? Colors.black : scheme.surface,
          child: SafeArea(
            child: Theme(
              data: image
                  ? Theme.of(context).copyWith(
                      colorScheme: ColorScheme.fromSeed(
                        seedColor: scheme.primary,
                        brightness: Brightness.dark,
                      ),
                    )
                  : Theme.of(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            container: true,
                            header: true,
                            label: controller.ref.filename,
                            child: ExcludeSemantics(
                              child: Text(
                                controller.ref.filename,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(color: foreground),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        Semantics(
                          container: true,
                          button: true,
                          enabled: true,
                          label:
                              '${l10n.attachment_close} · '
                              '${controller.ref.filename}',
                          onTap: () => Navigator.of(context).pop(),
                          child: ExcludeSemantics(
                            child: IconButton(
                              key: const Key('attachment-preview-close'),
                              tooltip: l10n.attachment_close,
                              color: foreground,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              icon: const Icon(Icons.close),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(child: _content(context)),
                  if (_apdBool(
                    () => rust_apd.apdFeedbackVisible(
                      hasFeedback: feedback != null,
                    ),
                  ))
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Semantics(
                        container: true,
                        liveRegion: true,
                        label: feedback,
                        child: ExcludeSemantics(
                          child: Text(
                            feedback!,
                            style: TextStyle(color: foreground),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: AttachmentActions(controller: controller),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _content(BuildContext context) {
    final bytes = controller.bytes;
    final extension = controller.ref.extension;
    final hasBytes = bytes != null;
    final loading = controller.loading;
    // Flags computed in original order; supported() stays short-circuited.
    final image = hasBytes && attachmentIsImage(extension);
    final audio = hasBytes && !image && attachmentIsAudio(extension);
    final video = hasBytes && !image && !audio && attachmentIsVideo(extension);
    final videoSupported =
        video && !isParkedAutomotive && attachmentVideoPreviewSupported();
    final document =
        hasBytes &&
        !image &&
        !audio &&
        !videoSupported &&
        attachmentIsDocument(extension);
    final pdf =
        hasBytes &&
        !image &&
        !audio &&
        !videoSupported &&
        !document &&
        extension == 'pdf';
    final pdfSupported = pdf && attachmentPdfPreviewSupported();
    final text =
        hasBytes &&
        !image &&
        !audio &&
        !videoSupported &&
        !document &&
        !pdf &&
        attachmentIsText(extension);
    final code = _apdCode(
      () => rust_apd.apdContentCode(
        hasBytes: hasBytes,
        loading: loading,
        image: image,
        audio: audio,
        parked: isParkedAutomotive,
        video: video,
        videoSupported: videoSupported,
        document: document,
        pdf: pdf,
        pdfSupported: pdfSupported,
        text: text,
      ),
      9,
    );
    if (code == 0) {
      return Center(
        child: Semantics(
          label: context.l10n.attachment_loading,
          child: const CircularProgressIndicator(),
        ),
      );
    }
    if (code == 1 || bytes == null) {
      return Center(
        child: Semantics(
          container: true,
          button: true,
          enabled: true,
          label:
              '${context.l10n.attachment_retry} · '
              '${controller.ref.filename}',
          onTap: () => unawaited(controller.ensureBytes()),
          child: ExcludeSemantics(
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => unawaited(controller.ensureBytes()),
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.attachment_retry),
            ),
          ),
        ),
      );
    }
    if (code == 2) {
      return InteractiveViewer(
        key: const Key('attachment-image-preview'),
        minScale: 0.5,
        maxScale: 8,
        child: Center(
          child: attachmentImage(
            context,
            bytes,
            semanticLabel: controller.ref.filename,
          ),
        ),
      );
    }
    if (code == 3) {
      return Center(
        child: SingleChildScrollView(
          child: AttachmentAudioPreview(
            key: ObjectKey(controller),
            sourceIdentity: controller,
            extension: extension,
            loadBytes: controller.ensureBytes,
            ownerValidity: ownerValidity,
            filename: controller.ref.filename,
          ),
        ),
      );
    }
    if (code == 4) {
      return AttachmentVideoPreview(
        key: ObjectKey(controller),
        bytes: bytes,
        extension: extension,
        filename: controller.ref.filename,
        playbackScope: playbackScope,
        playbackSource: controller.ref.path,
      );
    }
    if (code == 5) {
      return AttachmentDocumentPreview(
        key: ObjectKey(controller),
        bytes: bytes,
        extension: extension,
        filename: controller.ref.filename,
      );
    }
    if (code == 6) {
      return _AttachmentInfo(message: context.l10n.attachment_pdf_unavailable);
    }
    if (code == 7) {
      return _AttachmentPdfPreview(
        key: ObjectKey(controller),
        bytes: bytes,
        filename: controller.ref.filename,
      );
    }
    if (code == 8) {
      final content = AttachmentTextContent(bytes);
      final viewCode = _apdCode(
        () => rust_apd.apdTextViewCode(
          hasText: content.text != null,
          markdown: isMarkdownFilename(controller.ref.filename),
        ),
        2,
      );
      if (viewCode == 0) {
        return _AttachmentInfo(
          message: context.l10n.attachment_text_unavailable,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_apdBool(
            () => rust_apd.apdTruncatedVisible(truncated: content.truncated),
          ))
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(context.l10n.attachment_text_truncated),
            ),
          Expanded(
            child: viewCode == 1
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: MarkdownFilePreview(
                      key: ObjectKey(controller),
                      text: content.text!,
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      content.text!,
                      key: const Key('attachment-text-preview'),
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
                    ),
                  ),
          ),
        ],
      );
    }
    return _AttachmentInfo(message: context.l10n.attachment_no_inline_preview);
  }
}

Widget attachmentImage(
  BuildContext context,
  Uint8List bytes, {
  bool thumbnail = false,
  String? semanticLabel,
}) => Image(
  semanticLabel: semanticLabel,
  // Both dimensions are bounded, including pathological aspect ratios. Fit
  // preserves aspect ratio without allocating a full-resolution RGBA image.
  image: ResizeImage(
    MemoryImage(bytes),
    width: _apdCode(() => rust_apd.apdImageBound(thumbnail: thumbnail), 2048),
    height: _apdCode(() => rust_apd.apdImageBound(thumbnail: thumbnail), 2048),
    policy: ResizeImagePolicy.fit,
  ),
  fit: BoxFit.contain,
  errorBuilder: (context, error, stackTrace) =>
      _AttachmentInfo(message: context.l10n.attachment_image_failed),
);

class _AttachmentInfo extends StatelessWidget {
  const _AttachmentInfo({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.description_outlined,
            size: 40,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    ),
  );
}

class _AttachmentPdfPreview extends StatefulWidget {
  const _AttachmentPdfPreview({super.key, required this.bytes, this.filename});
  final Uint8List bytes;

  /// Display name for semantics labels only.
  final String? filename;
  @override
  State<_AttachmentPdfPreview> createState() => _AttachmentPdfPreviewState();
}

class _AttachmentPdfPreviewState extends State<_AttachmentPdfPreview> {
  AttachmentPdfDocument? _document;
  Uint8List? _pageBytes;
  var _page = 0;
  var _generation = 0;
  var _loading = true;
  var _failed = false;
  var _rendering = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final generation = _generation;
    try {
      final document = await AttachmentPdfDocument.open(widget.bytes);
      if (!mounted ||
          _apdBool(
            () => rust_apd.apdPdfStale(
              mounted: mounted,
              generationSame: generation == _generation,
            ),
          )) {
        await _close(document);
        return;
      }
      _document = document;
      await _render(0);
      if (!mounted ||
          _apdBool(
            () => rust_apd.apdPdfStale(
              mounted: mounted,
              generationSame: generation == _generation,
            ),
          )) {
        return;
      }
    } catch (e) {
      if (e is _ApdPlanError || e is AttachmentPdfPlanError) rethrow;
      if (!mounted ||
          _apdBool(
            () => rust_apd.apdPdfStale(
              mounted: mounted,
              generationSame: generation == _generation,
            ),
          )) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _render(int page) async {
    final document = _document;
    if (_apdBool(
      () => rust_apd.apdPdfRenderRefused(
        hasDocument: document != null,
        rendering: _rendering,
      ),
    )) {
      return;
    }
    _rendering = true;
    final generation = _generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final bytes = await document!.render(page);
      if (!mounted ||
          _apdBool(
            () => rust_apd.apdPdfRenderStale(
              mounted: mounted,
              generationSame: generation == _generation,
              sameDocument: identical(document, _document),
            ),
          )) {
        return;
      }
      setState(() {
        _page = page;
        _pageBytes = bytes;
        _loading = false;
      });
    } catch (e) {
      if (e is _ApdPlanError || e is AttachmentPdfPlanError) rethrow;
      if (!mounted ||
          _apdBool(
            () => rust_apd.apdPdfStale(
              mounted: mounted,
              generationSame: generation == _generation,
            ),
          )) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    } finally {
      if (generation == _generation) _rendering = false;
    }
  }

  static Future<void> _close(AttachmentPdfDocument document) async {
    try {
      await document.close();
    } catch (e) {
      if (e is _ApdPlanError || e is AttachmentPdfPlanError) rethrow;
      /* Native teardown may have already closed it. */
    }
  }

  @override
  void dispose() {
    _generation++;
    final document = _document;
    _document = null;
    if (document != null) {
      unawaited(_close(document));
    }
    super.dispose();
  }

  String _withFilename(String base) {
    final filename = widget.filename;
    return filename == null || filename.isEmpty ? base : '$base · $filename';
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    final l10n = context.l10n;
    final bodyCode = _apdCode(
      () => rust_apd.apdPdfBodyCode(loading: _loading, failed: _failed),
      2,
    );
    return Column(
      children: [
        Expanded(
          child: bodyCode == 0
              ? Center(
                  child: Semantics(
                    label: l10n.attachment_loading,
                    child: const CircularProgressIndicator(),
                  ),
                )
              : bodyCode == 1
              ? _AttachmentInfo(message: l10n.attachment_pdf_failed)
              : InteractiveViewer(
                  key: const Key('attachment-pdf-preview'),
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(
                      _pageBytes!,
                      semanticLabel: document == null
                          ? widget.filename
                          : widget.filename == null || widget.filename!.isEmpty
                          ? l10n.attachment_pdf_page(
                              _apdCount(
                                () => rust_apd.apdPdfPageLabel(page: _page),
                              ),
                              document.pageCount,
                            )
                          : '${widget.filename} · '
                                '${l10n.attachment_pdf_page(_apdCount(() => rust_apd.apdPdfPageLabel(page: _page)), document.pageCount)}',
                      gaplessPlayback: true,
                      errorBuilder: (_, error, stackTrace) =>
                          _AttachmentInfo(message: l10n.attachment_pdf_failed),
                    ),
                  ),
                ),
        ),
        if (_apdBool(
              () => rust_apd.apdPdfNavVisible(hasDocument: document != null),
            ) &&
            document != null)
          Builder(
            builder: (context) {
              final prevEnabled = _apdBool(
                () =>
                    rust_apd.apdPdfPrevEnabled(loading: _loading, page: _page),
              );
              final nextEnabled = _apdBool(
                () => rust_apd.apdPdfNextEnabled(
                  loading: _loading,
                  page: _page,
                  pageCount: document.pageCount,
                ),
              );
              final pageText = l10n.attachment_pdf_page(
                _apdCount(() => rust_apd.apdPdfPageLabel(page: _page)),
                document.pageCount,
              );
              void previous() => unawaited(_render(_page - 1));
              void next() => unawaited(_render(_page + 1));
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Semantics(
                    container: true,
                    button: true,
                    enabled: prevEnabled,
                    label: _withFilename(l10n.attachment_previous_page),
                    onTap: prevEnabled ? previous : null,
                    child: ExcludeSemantics(
                      child: IconButton(
                        key: const Key('attachment-pdf-previous'),
                        tooltip: l10n.attachment_previous_page,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: prevEnabled ? previous : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                    ),
                  ),
                  Flexible(
                    child: Semantics(
                      container: true,
                      label: _withFilename(pageText),
                      child: ExcludeSemantics(child: Text(pageText)),
                    ),
                  ),
                  Semantics(
                    container: true,
                    button: true,
                    enabled: nextEnabled,
                    label: _withFilename(l10n.attachment_next_page),
                    onTap: nextEnabled ? next : null,
                    child: ExcludeSemantics(
                      child: IconButton(
                        key: const Key('attachment-pdf-next'),
                        tooltip: l10n.attachment_next_page,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: nextEnabled ? next : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}
