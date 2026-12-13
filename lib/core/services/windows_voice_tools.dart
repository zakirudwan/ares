/// Windows voice-draft media tools.
///
/// Mirrors the Swift `voice_draft` channel (duration / join) for the Windows
/// build. Fragments are AAC-LC M4A at 16 kHz, one channel, written by the
/// `record` plugin. Joining re-encodes at the same settings with ffmpeg; the
/// Swift implementation uses AVAssetExportSession, and the Android and iOS
/// implementations read through a native channel — this is the Dart-side
/// equivalent used on Windows.
library;

import 'dart:io';

import '../../src/rust/api/audio_voice.dart' as rust_av;

/// Rust-only plan failure: native throw or malformed/out-of-range plan.
/// Fail-loud; genuine declines (-1/[] inexact or non-ASCII path, where
/// Dart stays exact) fall through to Dart plain.
final class WindowsVoiceToolsPlanError extends StateError {
  WindowsVoiceToolsPlanError(super.message);
}

T _rustAv<T>(T Function() call) {
  try {
    return call();
  } on WindowsVoiceToolsPlanError {
    rethrow;
  } catch (err) {
    throw WindowsVoiceToolsPlanError('windows voice plan failed: $err');
  }
}

int _avCode(int code, String what) {
  if (code != 0 && code != 1) {
    throw WindowsVoiceToolsPlanError('windows voice $what code invalid: $code');
  }
  return code;
}

int _durationMs(double seconds) {
  final plan = _rustAv(() => rust_av.voiceDurationPlan(seconds: seconds));
  if (plan.length == 1) {
    if (!plan.first.isFinite ||
        plan.first.abs() > 9007199254740992 ||
        plan.first != plan.first.truncateToDouble()) {
      throw WindowsVoiceToolsPlanError('windows voice duration invalid');
    }
    return plan.first.toInt();
  }
  if (plan.isNotEmpty) {
    throw WindowsVoiceToolsPlanError('windows voice duration plan invalid');
  }
  // Decline: inexact/huge seconds, Dart rounding decides plain.
  return (seconds * 1000).round();
}

class WindowsVoiceTools {
  WindowsVoiceTools({this.ffprobePath, this.ffmpegPath});

  /// Explicit executables (tests). When null, the bundled ones are used.
  final String? ffprobePath;
  final String? ffmpegPath;

  /// Same bounds as the Swift implementation.
  static const int maxFileBytes = 6 * 1024 * 1024;
  static const int maxDurationMs = 600 * 1000;

  static String _nameFor(String base) {
    final name = _rustAv(
      () => rust_av.voiceToolName(base: base, isWindows: Platform.isWindows),
    );
    final expected = Platform.isWindows ? '$base.exe' : base;
    if (name != expected) {
      throw WindowsVoiceToolsPlanError('windows voice tool name invalid');
    }
    return name;
  }

  /// Only the executables shipped beside the app are used: an `ffmpeg`
  /// folder next to the executable. Nothing is looked up on PATH, in the
  /// environment or in shared locations, so another program on the machine
  /// cannot substitute its own binary.
  static Future<String?> _resolve({
    String? explicit,
    required String base,
  }) async {
    final resolveCode = _rustAv(
      () => rust_av.voiceResolveCode(
        hasExplicit: explicit != null && explicit.isNotEmpty,
      ),
    );
    if (_avCode(resolveCode, 'resolve') == 1) {
      return explicit;
    }
    final candidate =
        '${File(Platform.resolvedExecutable).parent.path}'
        '${Platform.pathSeparator}ffmpeg${Platform.pathSeparator}${_nameFor(base)}';
    try {
      if (await File(candidate).exists()) return candidate;
    } on WindowsVoiceToolsPlanError {
      rethrow;
    } catch (_) {}
    return null;
  }

  /// Returns the file's existence and non-directory state (shared by all ops).
  static Future<bool> _fileIsOwned(
    String path,
    Directory voiceDraftsRoot,
  ) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final length = await file.length();
    final ownedCode = _rustAv(
      () => rust_av.voiceOwnedCode(
        parentMatch: file.parent.path == voiceDraftsRoot.path,
        path: path,
        length: length.toDouble(),
      ),
    );
    if (ownedCode == 0 || ownedCode == 1) return ownedCode == 1;
    if (ownedCode != -1) {
      throw WindowsVoiceToolsPlanError(
        'windows voice owned code invalid: $ownedCode',
      );
    }
    // Decline: non-ASCII path/inexact length, Dart decides plain.
    if (file.parent.path != voiceDraftsRoot.path) return false;
    if (!path.toLowerCase().endsWith('.m4a')) return false;
    return length >= 1 && length <= maxFileBytes;
  }

  /// ffprobe duration in milliseconds. Throws [StateError] when the file is
  /// not owned or probing fails; callers keep the same contract as the
  /// native `duration` channel (absent/failure -> Duration.zero is the
  /// caller's decision).
  Future<int> durationMs(String path, Directory voiceDraftsRoot) async {
    if (!await _fileIsOwned(path, voiceDraftsRoot)) {
      throw StateError('Invalid voice draft media path.');
    }
    final probe = await _resolve(explicit: ffprobePath, base: 'ffprobe');
    if (probe == null) {
      throw StateError('ffprobe is not available.');
    }
    late ProcessResult result;
    try {
      result = await Process.run(probe, [
        '-v',
        'error',
        '-show_entries',
        'format=duration',
        '-of',
        'csv=p=0',
        path,
      ]);
    } catch (_) {
      throw StateError('ffprobe is not available.');
    }
    if (result.exitCode != 0) {
      throw StateError('ffprobe failed (exit ${result.exitCode}).');
    }
    final seconds = double.tryParse(result.stdout.toString().trim()) ?? 0.0;
    return _durationMs(seconds);
  }

  /// Concat [paths] (all .m4a fragments owned by [voiceDraftsRoot]) into
  /// [output]. Returns true on success, false otherwise. [output] must live in
  /// the same directory — mirroring the native channel's ownership contract.
  Future<bool> join({
    required List<String> paths,
    required String output,
    required Directory voiceDraftsRoot,
  }) async {
    final outputDirectory = File(output).parent.path;
    final joinCode = _rustAv(
      () => rust_av.voiceJoinGateCode(
        count: paths.length,
        allSameDir: paths.every((p) => File(p).parent.path == outputDirectory),
      ),
    );
    if (_avCode(joinCode, 'joinGate') == 0) {
      return false;
    }
    for (final path in paths) {
      if (!await _fileIsOwned(path, voiceDraftsRoot)) return false;
    }
    final probe = await _resolve(explicit: ffprobePath, base: 'ffprobe');
    if (probe == null) return false;
    var totalMs = 0;
    for (final path in paths) {
      late ProcessResult result;
      try {
        result = await Process.run(probe, [
          '-v',
          'error',
          '-show_entries',
          'format=duration',
          '-of',
          'csv=p=0',
          path,
        ]);
      } catch (_) {
        return false;
      }
      if (result.exitCode != 0) return false;
      final seconds = double.tryParse(result.stdout.toString().trim()) ?? 0.0;
      totalMs += _durationMs(seconds);
    }
    final totalCode = _rustAv(
      () => rust_av.voiceTotalCode(totalMs: totalMs.toDouble()),
    );
    if (totalCode == 0) return false;
    if (totalCode == -1) {
      // Decline: inexact total, Dart bound decides plain.
      if (totalMs > maxDurationMs) return false;
    } else if (totalCode != 1) {
      throw WindowsVoiceToolsPlanError(
        'windows voice total code invalid: $totalCode',
      );
    }

    final ffmpeg = await _resolve(explicit: ffmpegPath, base: 'ffmpeg');
    if (ffmpeg == null) return false;

    final inputArgs = <String>[];
    for (final path in paths) {
      inputArgs.addAll(['-i', path]);
    }
    final inputLabels = _rustAv(
      () => rust_av.voiceConcatFilter(count: paths.length),
    );
    final expectedLabels =
        '${List.generate(paths.length, (i) => '[$i:a]').join()}'
        'concat=n=${paths.length}:v=0:a=1[out]';
    if (inputLabels != expectedLabels) {
      throw WindowsVoiceToolsPlanError('windows voice concat filter invalid');
    }
    final outputExistedBefore = await File(output).exists();
    late ProcessResult result;
    try {
      result = await Process.run(ffmpeg, [
        '-y',
        '-v',
        'error',
        ...inputArgs,
        '-filter_complex',
        inputLabels,
        '-map',
        '[out]',
        '-c:a',
        'aac',
        '-b:a',
        '64000',
        '-ar',
        '16000',
        output,
      ]);
    } catch (_) {
      return false;
    }
    if (result.exitCode != 0) return false;
    final out = File(output);
    final outExists = await out.exists();
    final outLength = outExists ? await out.length() : 0;
    final outCode = _rustAv(
      () => rust_av.voiceOutputCode(
        exists: outExists,
        length: outLength.toDouble(),
      ),
    );
    if (outCode == 0 || outCode == 1) return outCode == 1;
    if (outCode != -1) {
      // Roll back the joined output so a retry starts clean.
      try {
        if (outExists && !outputExistedBefore) await out.delete();
      } catch (_) {}
      throw WindowsVoiceToolsPlanError(
        'windows voice output code invalid: $outCode',
      );
    }
    // Decline: inexact length, Dart decides plain.
    return outExists && outLength > 0;
  }
}
