import 'dart:io';

import '../models/attachment_draft.dart';
import 'android_share_intent_service.dart';
import 'attachment_draft_service.dart';
import '../../src/rust/api/chrome_preparer.dart' as rust_cp;
import '../../src/rust/frb_generated.dart' show RustLib;

int _sharedCode(int Function() rust, int fallback) {
  try {
    RustLib.init().catchError((Object _) {});
    return rust();
  } catch (_) {
    return fallback;
  }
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
    final cleanup = _sharedCode(
      () => rust_cp.sharedCleanupCode(prepared: drafts.length),
      drafts.isEmpty ? 0 : 1,
    );
    for (final draft in cleanup == 1 ? drafts : const <AttachmentDraft>[]) {
      try {
        await File(draft.cachedPath).delete();
      } catch (_) {}
    }
    rethrow;
  }
}
