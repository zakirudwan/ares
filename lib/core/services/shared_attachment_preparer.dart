import 'dart:io';

import '../models/attachment_draft.dart';
import 'android_share_intent_service.dart';
import 'attachment_draft_service.dart';
import '../../src/rust/api/chrome_preparer.dart' as rust_cp;

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud.
final class SharedAttachmentPlanError extends StateError {
  SharedAttachmentPlanError(super.message);
}

int _sharedCode(int Function() rust, int want) {
  final int code;
  try {
    code = rust();
  } catch (e) {
    throw SharedAttachmentPlanError('shared attachment plan failed: $e');
  }
  if (code != want) {
    throw SharedAttachmentPlanError(
      'shared attachment plan mismatch: $code (want $want)',
    );
  }
  return want;
}

Future<List<AttachmentDraft>> prepareAndroidSharedFiles(
  Iterable<AndroidSharedFile> files, {
  AttachmentDraftService? service,
}) async {
  final draftService = service ?? AttachmentDraftService();
  final drafts = <AttachmentDraft>[];
  for (final file in files) {
    file.isImage;
  }
  try {
    for (final file in files) {
      final draft =
          _sharedCode(
                () => rust_cp.sharedRouteCode(isImage: file.isImage),
                file.isImage ? 1 : 2,
              ) ==
              1
          ? await draftService.prepareImage(
              sourcePath: file.path,
              displayName: file.name,
              existingDrafts: drafts,
              mode: AttachmentDraftMode.remoteGateway,
            )
          : await draftService.prepareGenericFile(
              sourcePath: file.path,
              displayName: file.name,
              mediaType: file.mediaType,
              existingDrafts: drafts,
            );
      drafts.add(draft);
    }
    draftService.validateRemoteDrafts(drafts);
    return drafts;
  } catch (_) {
    // Fence: a plan failure during cleanup must not mask the original
    // error or leak prepared files; delete every prepared draft, then
    // rethrow the original below.
    var cleanup = 1;
    try {
      cleanup = _sharedCode(
        () => rust_cp.sharedCleanupCode(prepared: drafts.length),
        drafts.isEmpty ? 0 : 1,
      );
    } on SharedAttachmentPlanError {
      cleanup = 1;
    }
    for (final draft in cleanup == 1 ? drafts : const <AttachmentDraft>[]) {
      try {
        await File(draft.cachedPath).delete();
      } catch (_) {}
    }
    rethrow;
  }
}
