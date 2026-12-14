import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../src/rust/api/transcript_export.dart' as rust_export;
import 'remote_workspace.dart' show HistoryExport;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class TranscriptExportPlanError extends StateError {
  TranscriptExportPlanError(super.message);
}

T _exportPlanWrap<T>(T Function() call) {
  try {
    return call();
  } on TranscriptExportPlanError {
    rethrow;
  } catch (err) {
    throw TranscriptExportPlanError('plan failed: $err');
  }
}

/// Rust export plan `[route, mimeCode]` exact vs Dart routing.
List<int> _exportPlan(HistoryExport export) {
  final mobile =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  final linux = defaultTargetPlatform == TargetPlatform.linux;
  final wantRoute = mobile ? 2 : (linux ? 1 : 0);
  final wantMime = switch (export.format) {
    'json' => 0,
    'md' => 1,
    'html' => 2,
    _ => -1,
  };
  final plan = _exportPlanWrap(
    () => rust_export.transcriptExportPlan(
      platformIndex: defaultTargetPlatform.index,
      format: export.format,
    ),
  );
  // Decline sah: unknown platform index keeps Dart routing; unknown
  // format keeps route with Dart mime map (mime -1).
  if (plan.length == 2 && plan[0] == -1) {
    if (defaultTargetPlatform.index >= 0 && defaultTargetPlatform.index <= 5) {
      throw TranscriptExportPlanError('export declined known platform');
    }
    return [wantRoute, wantMime];
  }
  if (plan.length != 2 || plan[0] != wantRoute || plan[1] != wantMime) {
    throw TranscriptExportPlanError('export mismatch: $plan');
  }
  return plan;
}

/// Where an exported transcript went.
enum TranscriptExportOutcome {
  /// Written to the file the person chose in the save dialog.
  saved,

  /// Handed to the system share sheet as a file.
  shared,

  /// The dialog or sheet was dismissed; nothing was kept.
  cancelled,
}

typedef TranscriptExportSaver =
    Future<TranscriptExportOutcome> Function(HistoryExport export);

const _mimeTypes = {
  'json': 'application/json',
  'md': 'text/markdown',
  'html': 'text/html',
};

/// Saves an exported transcript as a FILE, never as text in a share sheet.
///
/// On desktop it is a save-as dialog, as Hermes Desktop's `saveTextFileAs`.
/// Android and iOS have no such dialog to rely on, so the transcript is
/// written to the app cache, shared as that file, and deleted afterwards.
Future<TranscriptExportOutcome> saveTranscriptExport(
  HistoryExport export,
) async {
  final bytes = Uint8List.fromList(utf8.encode(export.content));
  final plan = _exportPlan(export);
  final mobile = plan[0] == 2;
  if (!mobile) {
    // file_picker writes the bytes itself on Windows and macOS; its Linux
    // dialog only returns the chosen path.
    final linux = plan[0] == 1;
    final path = await FilePicker.saveFile(
      fileName: export.filename,
      bytes: linux ? null : bytes,
    );
    if (path == null) return TranscriptExportOutcome.cancelled;
    if (linux) await File(path).writeAsBytes(bytes, flush: true);
    return TranscriptExportOutcome.saved;
  }
  final cache = await getTemporaryDirectory();
  final folder = await Directory(
    '${cache.path}/transcript-export',
  ).create(recursive: true);
  final file = File('${folder.path}/${export.filename}');
  await file.writeAsBytes(bytes, flush: true);
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        subject: export.filename,
        files: [
          XFile(
            file.path,
            mimeType: plan[1] >= 0
                ? const [
                    'application/json',
                    'text/markdown',
                    'text/html',
                  ][plan[1]]
                : _mimeTypes[export.format],
          ),
        ],
      ),
    );
    return result.status == ShareResultStatus.dismissed
        ? TranscriptExportOutcome.cancelled
        : TranscriptExportOutcome.shared;
  } finally {
    try {
      await file.delete();
    } catch (_) {
      // Already gone, or still held by the receiving app: the cache is the
      // system's to clear.
    }
  }
}
