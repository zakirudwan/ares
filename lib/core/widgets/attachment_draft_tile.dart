import 'dart:io';

import 'package:flutter/material.dart';

import '../../src/rust/api/attachment_draft_tile.dart' as rust_adt;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../theme/hermes_theme.dart';

import '../models/attachment_draft.dart';
import 'attachment_audio_preview.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

bool _rustAdtInitStarted = false;

void _noteRustAdtFailure() {
  if (!_rustAdtInitStarted) {
    _rustAdtInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _adtCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustAdtFailure();
    return fallback();
  }
}

int _adtStatusCode(AttachmentDraftStatus status) => switch (status) {
  AttachmentDraftStatus.ready => 0,
  AttachmentDraftStatus.uploading => 1,
  AttachmentDraftStatus.attached => 2,
  AttachmentDraftStatus.failed => 3,
};

class AttachmentDraftTile extends StatelessWidget {
  final AttachmentDraft draft;
  final Object? previewOwner;
  final int index;
  final int total;
  final bool busy;
  final VoidCallback onMovePrevious;
  final VoidCallback onMoveNext;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  const AttachmentDraftTile({
    required this.draft,
    this.previewOwner,
    required this.index,
    required this.total,
    required this.busy,
    required this.onMovePrevious,
    required this.onMoveNext,
    required this.onRetry,
    required this.onRemove,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final statusCode = _adtStatusCode(draft.status);
    final subtitleCode = _adtCode(
      () => rust_adt.adtSubtitleCode(statusCode: statusCode).toInt(),
      () => draft.status == AttachmentDraftStatus.failed ? 1 : 0,
    );
    final trailingCode = _adtCode(
      () => rust_adt
          .adtTrailingActionCode(statusCode: statusCode, busy: busy)
          .toInt(),
      () => draft.status == AttachmentDraftStatus.failed
          ? (busy ? 1 : 0)
          : (busy ? 3 : 2),
    );
    final moveMask = _adtCode(
      () =>
          rust_adt.adtMoveMask(busy: busy, index: index, total: total).toInt(),
      () => (busy || index == 0 ? 0 : 1) | (busy || index == total - 1 ? 0 : 2),
    );
    return Semantics(
      container: true,
      label: context.l10n.attachment_of(index + 1, total),
      value: _statusLabel(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              minVerticalPadding: 4,
              leading: ExcludeSemantics(child: _leading(context)),
              title: ExcludeSemantics(
                child: Text(
                  draft.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              subtitle: ExcludeSemantics(
                child: Text(
                  switch (subtitleCode) {
                    1 => context.l10n.upload_failed_tap_retry,
                    0 =>
                      '${_formatFileSize(draft.byteLength)} • ${_statusLabel(context)}',
                    _ =>
                      draft.status == AttachmentDraftStatus.failed
                          ? context.l10n.upload_failed_tap_retry
                          : '${_formatFileSize(draft.byteLength)} • ${_statusLabel(context)}',
                  },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _semanticIconButton(
                    icon: Icons.arrow_upward,
                    label: context.l10n.move_attachment_previous,
                    onPressed: moveMask & 1 == 0 ? null : onMovePrevious,
                  ),
                  _semanticIconButton(
                    icon: Icons.arrow_downward,
                    label: context.l10n.move_attachment_next,
                    onPressed: moveMask & 2 == 0 ? null : onMoveNext,
                  ),
                  switch (trailingCode) {
                    0 || 1 => _semanticIconButton(
                      icon: Icons.refresh,
                      label: context.l10n.retry_upload,
                      onPressed: trailingCode == 1 ? null : onRetry,
                    ),
                    2 || 3 => _semanticIconButton(
                      icon: Icons.close,
                      label: context.l10n.remove_attachment,
                      onPressed: trailingCode == 3 ? null : onRemove,
                    ),
                    _ =>
                      draft.status == AttachmentDraftStatus.failed
                          ? _semanticIconButton(
                              icon: Icons.refresh,
                              label: context.l10n.retry_upload,
                              onPressed: busy ? null : onRetry,
                            )
                          : _semanticIconButton(
                              icon: Icons.close,
                              label: context.l10n.remove_attachment,
                              onPressed: busy ? null : onRemove,
                            ),
                  },
                ],
              ),
            ),
          ),
          AttachmentDraftAudioPreview(draft: draft, owner: previewOwner),
        ],
      ),
    );
  }

  String _statusLabel(BuildContext context) {
    final code = _adtCode(
      () => rust_adt
          .adtStatusLabelCode(statusCode: _adtStatusCode(draft.status))
          .toInt(),
      () => _adtStatusCode(draft.status),
    );
    return switch (code) {
      0 => context.l10n.ready_to_upload,
      1 => context.l10n.upload_status_uploading,
      2 => context.l10n.upload_status_uploaded,
      3 => context.l10n.upload_failed,
      _ => switch (draft.status) {
        AttachmentDraftStatus.ready => context.l10n.ready_to_upload,
        AttachmentDraftStatus.uploading => context.l10n.upload_status_uploading,
        AttachmentDraftStatus.attached => context.l10n.upload_status_uploaded,
        AttachmentDraftStatus.failed => context.l10n.upload_failed,
      },
    };
  }

  Widget _leading(BuildContext context) {
    final code = _adtCode(
      () => rust_adt
          .adtLeadingCode(
            statusCode: _adtStatusCode(draft.status),
            isImage: draft.isImage,
          )
          .toInt(),
      () => switch (draft.status) {
        AttachmentDraftStatus.uploading => 0,
        AttachmentDraftStatus.attached => 1,
        AttachmentDraftStatus.failed => 2,
        AttachmentDraftStatus.ready => draft.isImage ? 3 : 4,
      },
    );
    return switch (code) {
      0 => const SizedBox.square(
        dimension: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      1 => Icon(
        Icons.check_circle_outline,
        color: HermesTokens.of(context).success,
      ),
      2 => Icon(
        Icons.error_outline,
        color: Theme.of(context).colorScheme.error,
      ),
      3 => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(draft.cachedPath),
          width: 44,
          height: 44,
          cacheWidth: 112,
          cacheHeight: 112,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
        ),
      ),
      4 => const Icon(Icons.description_outlined),
      _ => switch (draft.status) {
        AttachmentDraftStatus.uploading => const SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        AttachmentDraftStatus.attached => Icon(
          Icons.check_circle_outline,
          color: HermesTokens.of(context).success,
        ),
        AttachmentDraftStatus.failed => Icon(
          Icons.error_outline,
          color: Theme.of(context).colorScheme.error,
        ),
        AttachmentDraftStatus.ready when draft.isImage => ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.file(
            File(draft.cachedPath),
            width: 44,
            height: 44,
            cacheWidth: 112,
            cacheHeight: 112,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
          ),
        ),
        AttachmentDraftStatus.ready => const Icon(Icons.description_outlined),
      },
    };
  }

  Widget _semanticIconButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return Semantics(
      label: label,
      button: true,
      enabled: onPressed != null,
      excludeSemantics: true,
      child: IconButton(
        icon: Icon(icon, size: 20),
        tooltip: label,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    final code = _adtCode(
      () => rust_adt.adtSizeUnitCode(byteLength: bytes).toInt(),
      () => bytes < 1024 ? 0 : (bytes < 1024 * 1024 ? 1 : 2),
    );
    return switch (code) {
      0 => '$bytes B',
      1 => '${(bytes / 1024).toStringAsFixed(1)} KiB',
      2 => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB',
      _ =>
        bytes < 1024
            ? '$bytes B'
            : bytes < 1024 * 1024
            ? '${(bytes / 1024).toStringAsFixed(1)} KiB'
            : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB',
    };
  }
}
