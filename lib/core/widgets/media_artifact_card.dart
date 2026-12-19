import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hermes_android/core/l10n/l10n.dart';

import '../services/attachment_controller.dart';
import '../services/remote_files_client.dart';
import '../utils/attachment_types.dart';
import '../utils/media_tags.dart';
import 'attachment_preview_dialog.dart';
import 'attachment_audio_preview.dart';

import '../../src/rust/api/media_artifact_card.dart' as rust_mac;

final class _MacPlanError extends StateError {
  _MacPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _macBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _MacPlanError('media_artifact_card plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _macCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _MacPlanError('media_artifact_card plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _MacPlanError(
      'media_artifact_card plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count validated non-negative.
int _macCount(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _MacPlanError('media_artifact_card plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0) {
    throw _MacPlanError('media_artifact_card plan decline/out-of-range: $code');
  }
  return code;
}

/// Compatibility API for callers that explicitly request the share sheet.
/// New inline links should use [openMediaFilePreview] instead.
Future<void> downloadAndShareMediaFile({
  required RemoteFilesDataSource Function() filesClient,
  required MediaTagRef ref,
}) async {
  final controller = AttachmentController(ref: ref, filesClient: filesClient);
  try {
    await controller.share();
    if (_macBool(
      () =>
          rust_mac.macShareThrow(feedbackPresent: controller.feedback != null),
    )) {
      throw controller.lastError ?? StateError('Could not share attachment');
    }
  } finally {
    controller.dispose();
  }
}

final _inlinePreviews = Expando<Future<void>>();

/// Open a gateway-only preview from an inline link. The popup owns the client
/// and cancels its download when closed. Repeated taps cannot stack popups.
Future<void> openMediaFilePreview({
  required BuildContext context,
  required RemoteFilesDataSource Function() filesClient,
  required MediaTagRef ref,
  Object? sourceIdentity,
  InlineMediaPreviewOwner? owner,
}) async {
  if (!_macBool(() => rust_mac.macOpenProceed(mounted: context.mounted))) {
    return;
  }
  owner ??= InlineMediaPreviewScope.ownerOf(context);
  if (owner != null && !owner.accepts(filesClient, sourceIdentity, ref)) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  final existing = _inlinePreviews[navigator];
  if (_macBool(() => rust_mac.macExistingReturn(present: existing != null))) {
    return existing;
  }
  final completion = Completer<void>();
  _inlinePreviews[navigator] = completion.future;
  final controller = AttachmentController(ref: ref, filesClient: filesClient);
  final route = attachmentPreviewRoute(
    context: context,
    controller: controller,
  );
  owner?.attach(controller, route);
  try {
    // Begin before pushing the route: a first tap starts cancellation-aware
    // I/O immediately, without waiting for its entry animation or build.
    unawaited(controller.ensureBytes());
    await navigator.push(route);
  } finally {
    owner?.detach(controller);
    controller.dispose();
    _inlinePreviews[navigator] = null;
    completion.complete();
  }
}

/// Keeps inline-link popups owned by the originating bubble, not the root
/// Navigator. Replacing its authority/reference or evicting it revokes actions
/// immediately and removes only the captured popup after the build frame.
class InlineMediaPreviewScope extends StatefulWidget {
  const InlineMediaPreviewScope({
    super.key,
    required this.filesClient,
    required this.references,
    required this.builder,
    this.sourceIdentity,
  });

  final RemoteFilesDataSource Function()? filesClient;
  final Object? sourceIdentity;
  final List<MediaTagRef> references;
  final WidgetBuilder builder;

  @override
  State<InlineMediaPreviewScope> createState() => InlineMediaPreviewOwner();

  static InlineMediaPreviewOwner? ownerOf(BuildContext context) =>
      context.findAncestorStateOfType<InlineMediaPreviewOwner>();
}

class InlineMediaPreviewOwner extends State<InlineMediaPreviewScope> {
  AttachmentController? _controller;
  DialogRoute<void>? _route;

  bool _contains(MediaTagRef ref) => widget.references.any(
    (current) => _macBool(
      () => rust_mac.macContainsMatch(
        pathEq: current.path == ref.path,
        filenameEq: current.filename == ref.filename,
      ),
    ),
  );

  bool accepts(
    RemoteFilesDataSource Function() filesClient,
    Object? sourceIdentity,
    MediaTagRef ref,
  ) => _macBool(
    () => rust_mac.macOwnerAccepts(
      mounted: mounted,
      identityMode: widget.sourceIdentity != null || sourceIdentity != null,
      identityEq: widget.sourceIdentity == sourceIdentity,
      clientEq: widget.filesClient == filesClient,
      clientPresent: widget.filesClient != null,
      contains:
          mounted &&
              (widget.sourceIdentity != null || sourceIdentity != null
                  ? widget.sourceIdentity == sourceIdentity
                  : widget.filesClient == filesClient) &&
              widget.filesClient != null
          ? _contains(ref)
          : false,
    ),
  );

  void attach(AttachmentController controller, DialogRoute<void> route) {
    _controller = controller;
    _route = route;
  }

  void detach(AttachmentController controller) {
    // Plain fence: cleanup must never be plan-gated.
    if (!identical(controller, _controller)) {
      return;
    }
    _controller = null;
    _route = null;
  }

  void _release() {
    _controller?.dispose();
    _controller = null;
    final route = _route;
    _route = null;
    if (route == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = route.navigator;
      if (navigator != null && navigator.mounted && route.isActive) {
        navigator.removeRoute(route);
      }
    });
  }

  @override
  void didUpdateWidget(InlineMediaPreviewScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = _macBool(
      () => rust_mac.macSourceChanged(
        identityMode:
            widget.sourceIdentity != null || oldWidget.sourceIdentity != null,
        identityNeq: oldWidget.sourceIdentity != widget.sourceIdentity,
        clientNeq: oldWidget.filesClient != widget.filesClient,
      ),
    );
    if (_macBool(
      () => rust_mac.macScopeRelease(
        sourceChanged: sourceChanged,
        clientNull: widget.filesClient == null,
        controllerNotContains:
            _controller != null && !_contains(_controller!.ref),
      ),
    )) {
      _release();
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Builder(builder: widget.builder);
}

/// A gateway-host reference, never a phone-local filesystem path. Rendering a
/// card does not instantiate a client or fetch any bytes.
class MediaArtifactCard extends StatefulWidget {
  final MediaTagRef ref;
  final RemoteFilesDataSource Function() filesClient;

  /// Stable authority identity (e.g. connection/profile/session tuple) when
  /// callers recreate their factory closure on ordinary parent rebuilds.
  /// Without one, replacing the factory is conservatively a new source.
  final Object? sourceIdentity;
  final ValueListenable<bool>? ownerValidity;
  final bool Function()? isOwnerCurrent;

  const MediaArtifactCard({
    super.key,
    required this.ref,
    required this.filesClient,
    this.sourceIdentity,
    this.ownerValidity,
    this.isOwnerCurrent,
  });

  @override
  State<MediaArtifactCard> createState() => _MediaArtifactCardState();
}

class _MediaArtifactCardState extends State<MediaArtifactCard> {
  late AttachmentController _controller;
  var _openingPreview = false;
  DialogRoute<void>? _previewRoute;

  @override
  void initState() {
    super.initState();
    _createController();
  }

  void _authorityChanged() {
    // Plain fence: listener cleanup must not throw plan errors into the
    // notifier or strand other listeners.
    if (!(widget.ownerValidity?.value ?? true)) {
      _releaseController();
    }
    if (mounted) {
      setState(() {});
    }
  }

  void _createController() {
    final validity = widget.ownerValidity;
    final check = widget.isOwnerCurrent;
    _controller = AttachmentController(
      ref: widget.ref,
      filesClient: widget.filesClient,
      isOwnerCurrent: () => _macBool(
        () => rust_mac.macOwnerCurrent(
          validity: validity?.value ?? true,
          check: (validity?.value ?? true) ? (check?.call() ?? true) : false,
        ),
      ),
    );
    validity?.addListener(_authorityChanged);
    _controller.addListener(_changed);
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  void _releaseController() {
    _controller.removeListener(_changed);
    _controller.dispose();
    final route = _previewRoute;
    _previewRoute = null;
    if (route != null) {
      // didUpdateWidget/dispose can occur during the build phase. Remove the
      // captured old route after that frame, never pop an unrelated route.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = route.navigator;
        if (navigator != null && navigator.mounted && route.isActive) {
          navigator.removeRoute(route);
        }
      });
    }
  }

  @override
  void didUpdateWidget(MediaArtifactCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = _macBool(
      () => rust_mac.macSourceChanged(
        identityMode:
            widget.sourceIdentity != null || oldWidget.sourceIdentity != null,
        identityNeq: oldWidget.sourceIdentity != widget.sourceIdentity,
        clientNeq: oldWidget.filesClient != widget.filesClient,
      ),
    );
    if (_macBool(
      () => rust_mac.macCardRecreate(
        pathNeq: oldWidget.ref.path != widget.ref.path,
        filenameNeq: oldWidget.ref.filename != widget.ref.filename,
        sourceChanged: sourceChanged,
        validityNeq: oldWidget.ownerValidity != widget.ownerValidity,
      ),
    )) {
      oldWidget.ownerValidity?.removeListener(_authorityChanged);
      _releaseController();
      _openingPreview = false;
      _createController();
    }
  }

  @override
  void dispose() {
    widget.ownerValidity?.removeListener(_authorityChanged);
    _releaseController();
    super.dispose();
  }

  Future<void> _openPreview() async {
    if (_macBool(() => rust_mac.macOpenGuard(opening: _openingPreview))) {
      return;
    }
    final controller = _controller;
    setState(() => _openingPreview = true);
    try {
      final bytes = await controller.ensureBytes();
      if (_macBool(
        () => rust_mac.macOpenAbort(
          mounted: mounted,
          identical: identical(controller, _controller),
          active: controller.active,
          bytesPresent: bytes != null,
        ),
      )) {
        return;
      }
      if (!mounted) return;
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = attachmentPreviewRoute(
        context: context,
        controller: controller,
        ownerValidity: widget.ownerValidity,
      );
      _previewRoute = route;
      await navigator.push(route);
      if (_macBool(
        () => rust_mac.macAfterPushAbort(
          mounted: mounted,
          identical: identical(controller, _controller),
          active: controller.active,
        ),
      )) {
        return;
      }
      _previewRoute = null;
    } finally {
      // Plain fence: a plan failure must not leave _openingPreview stuck
      // or mask the primary error from the try body.
      final bool reset;
      try {
        reset = _macBool(
          () => rust_mac.macFinallyReset(
            mounted: mounted,
            identical: identical(controller, _controller),
            active: controller.active,
          ),
        );
      } on _MacPlanError {
        if (mounted && identical(controller, _controller)) {
          setState(() => _openingPreview = false);
        } else {
          _openingPreview = false;
        }
        rethrow;
      }
      if (reset) {
        setState(() => _openingPreview = false);
      }
    }
  }

  IconData get _icon {
    final extension = widget.ref.extension;
    final code = _macCode(
      () => rust_mac.macIconCode(
        isImageAsset: attachmentIsImageAsset(extension),
        isVideo: attachmentIsVideo(extension),
        isAudio: attachmentIsAudio(extension),
        isPdf: extension == 'pdf',
      ),
      4,
    );
    return switch (code) {
      0 => Icons.image_outlined,
      1 => Icons.movie_outlined,
      2 => Icons.audio_file_outlined,
      3 => Icons.picture_as_pdf_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
  }

  String? _largeProgressText(BuildContext context) {
    final controller = _controller;
    final branch = _macCode(
      () => rust_mac.macLargeBranchCode(
        streaming: controller.streamingLarge,
        progressPresent: controller.largeProgress != null,
      ),
      2,
    );
    if (branch == 0) return null;
    if (branch == 1) {
      final progress = controller.largeProgress!;
      return context.l10n.attachment_downloading_percent(
        (progress * 100).round(),
      );
    }
    return context.l10n.attachment_downloading_mb(
      _macCount(
        () => rust_mac.macLargeMb(received: controller.largeReceived ?? 0),
      ),
    );
  }

  String _subtitleText(
    BuildContext context,
    String? feedback,
    bool bytesPresent,
  ) {
    final large = _largeProgressText(context);
    final code = _macCode(
      () => rust_mac.macSubtitleCode(
        largePresent: large != null,
        feedbackPresent: feedback != null,
        bytesPresent: bytesPresent,
      ),
      3,
    );
    return switch (code) {
      0 => large!,
      1 => feedback!,
      2 => context.l10n.attachment_tap_to_preview,
      _ => context.l10n.media_card_tap_to_download,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    final bytes = controller.bytes;
    final feedback = attachmentFeedbackText(context, controller.feedback);
    final tapEnabled = _macBool(
      () => rust_mac.macTapEnabled(opening: _openingPreview),
    );
    final subtitle = _subtitleText(context, feedback, bytes != null);
    return Material(
      type: MaterialType.transparency,
      child: Container(
        key: Key('media-card-${widget.ref.path}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_macBool(
              () => rust_mac.macImageShown(
                isImage: attachmentIsImage(widget.ref.extension),
                bytesPresent: bytes != null,
              ),
            ))
              Semantics(
                container: true,
                button: true,
                enabled: tapEnabled,
                label:
                    '${widget.ref.filename} · '
                    '${context.l10n.attachment_tap_to_preview}',
                onTap: tapEnabled ? () => unawaited(_openPreview()) : null,
                child: ExcludeSemantics(
                  child: InkWell(
                    onTap: tapEnabled ? () => unawaited(_openPreview()) : null,
                    child: SizedBox(
                      height: 208,
                      child: attachmentImage(context, bytes!, thumbnail: true),
                    ),
                  ),
                ),
              ),
            if (_macBool(
              () => rust_mac.macAudioShown(
                isAudio: attachmentIsAudio(widget.ref.extension),
              ),
            ))
              AttachmentAudioPreview(
                sourceIdentity: _controller,
                extension: widget.ref.extension,
                loadBytes: _controller.ensureBytes,
                ownerValidity: widget.ownerValidity,
                filename: widget.ref.filename,
              ),
            // The ListTile ink needs its own transparent Material even when
            // the card is inside an opaque chat-bubble decoration.
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                dense: true,
                leading:
                    _macBool(
                      () => rust_mac.macLeadingLoading(
                        loading: controller.loading,
                        acting: controller.acting,
                      ),
                    )
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value: controller.largeProgress,
                          semanticsLabel: context.l10n.loading,
                        ),
                      )
                    : ExcludeSemantics(
                        child: Icon(_icon, color: theme.colorScheme.primary),
                      ),
                title: Semantics(
                  container: true,
                  button: true,
                  enabled: tapEnabled,
                  label: '${widget.ref.filename} · $subtitle',
                  onTap: tapEnabled ? () => unawaited(_openPreview()) : null,
                  child: ExcludeSemantics(
                    child: Text(
                      widget.ref.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                subtitle: feedback == null
                    ? ExcludeSemantics(
                        child: Text(
                          subtitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    : Semantics(
                        container: true,
                        liveRegion: true,
                        label: feedback,
                        child: ExcludeSemantics(
                          child: Text(
                            subtitle,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                trailing: AttachmentActions(controller: controller, card: true),
                onTap: tapEnabled ? () => unawaited(_openPreview()) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
