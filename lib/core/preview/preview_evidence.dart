import 'dart:typed_data';
import 'dart:ui';

import '../models/attachment_draft.dart';
import '../services/attachment_draft_service.dart';
import '../../src/rust/api/preview_release.dart' as rust_preview;

class PreviewPin {
  const PreviewPin(this.number, this.rect, this.selector, this.note, this.png);
  final int number;
  final Rect rect;
  final String selector, note;
  final Uint8List png;
}

typedef CommitPreviewDraft =
    void Function(String text, List<AttachmentDraft> crops);

/// Prepare all crops, verify the still-current composer and its current limits,
/// then append once. A failed/stale batch leaves neither chips nor text behind.
Future<void> stagePreviewEvidence({
  required String prompt,
  required List<PreviewPin> pins,
  required AttachmentDraftService service,
  required List<AttachmentDraft> existing,
  required void Function() check,
  required CommitPreviewDraft commit,
}) async {
  final prepared = <AttachmentDraft>[];
  try {
    for (final pin in pins) {
      check();
      prepared.add(
        await service.preparePreviewCrop(
          png: pin.png,
          pin: pin.number,
          existingDrafts: [...existing, ...prepared],
        ),
      );
    }
    check();
    service.validateRemoteDrafts([...existing, ...prepared]);
    commit(prompt, prepared);
  } catch (_) {
    await service.removeAll(prepared);
    rethrow;
  }
}

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class PreviewEvidencePlanError extends StateError {
  PreviewEvidencePlanError(super.message);
}

T _previewEvidencePlan<T>(T Function() call) {
  try {
    return call();
  } on PreviewEvidencePlanError {
    rethrow;
  } catch (err) {
    throw PreviewEvidencePlanError('plan failed: $err');
  }
}

String annotationPrompt(
  String origin,
  List<PreviewPin> pins, {
  required String Function(String origin) introduction,
}) {
  final intro = introduction(origin);
  final want = [
    intro,
    for (final p in pins)
      '#${p.number} · ${p.selector} · ${p.rect.left.round()},${p.rect.top.round()} (${p.rect.width.round()} × ${p.rect.height.round()}): ${p.note}',
  ].join('\n');
  final plan = _previewEvidencePlan(
    () => rust_preview.annotationPromptPlan(
      intro: intro,
      numbers: [for (final p in pins) p.number],
      selectors: [for (final p in pins) p.selector],
      notes: [for (final p in pins) p.note],
      rects: [
        for (final p in pins) ...[
          p.rect.left,
          p.rect.top,
          p.rect.width,
          p.rect.height,
        ],
      ],
    ),
  );
  // Decline sah: non-ASCII text or non-finite rect keeps Dart plain join.
  if (plan == null) {
    final plainText = [
      intro,
      for (final p in pins) ...[p.selector, p.note],
    ].every((v) => v.codeUnits.every((unit) => unit <= 127));
    final finite = pins.every(
      (p) =>
          p.rect.left.isFinite &&
          p.rect.top.isFinite &&
          p.rect.width.isFinite &&
          p.rect.height.isFinite,
    );
    if (plainText && finite) {
      throw PreviewEvidencePlanError('annotation declined plain input');
    }
    return want;
  }
  if (plan != want) throw PreviewEvidencePlanError('annotation mismatch');
  return plan;
}
