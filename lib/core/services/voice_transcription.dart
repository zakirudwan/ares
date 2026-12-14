import 'dart:convert';
import 'dart:io';

import '../../src/rust/api/voice_legal.dart' as rust_voice;
import '../parked_automotive.dart';
import 'connection_manager.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class VoiceTranscriptionPlanError extends StateError {
  VoiceTranscriptionPlanError(super.message);
}

T _voicePlan<T>(T Function() call) {
  try {
    return call();
  } on VoiceTranscriptionPlanError {
    rethrow;
  } catch (err) {
    throw VoiceTranscriptionPlanError('plan failed: $err');
  }
}

bool _voiceSizeOk(int size) {
  final want = size != 0 && size <= 6 * 1024 * 1024;
  final result = _voicePlan(
    () => rust_voice.voiceSizeOk(size: size.toDouble()),
  );
  if (result != want) {
    throw VoiceTranscriptionPlanError('voice size mismatch');
  }
  return want;
}

/// Uses the configured Hermes server's existing authenticated STT route.
/// No provider credentials, third-party URL or client-side recognizer is used.
Future<String> transcribeVoiceRecording(
  DashboardClient dashboard,
  String path,
) async {
  if (isParkedAutomotive) throw const VoiceTranscriptionException();
  final file = File(path);
  final size = await file.length();
  if (!_voiceSizeOk(size)) {
    throw const VoiceTranscriptionException();
  }
  final bytes = await file.readAsBytes();
  if (!_voiceSizeOk(bytes.length)) {
    throw const VoiceTranscriptionException();
  }
  try {
    final result = await dashboard.transcribeAudioRecording(
      'data:audio/mp4;base64,${base64Encode(bytes)}',
    );
    final transcript = result['transcript'];
    final want =
        (result['ok'] != true ||
            transcript is! String ||
            transcript.trim().isEmpty)
        ? null
        : transcript.trim();
    final plan = _voicePlan(
      () => rust_voice.voiceResultPlan(
        ok: result['ok'] == true,
        transcript: transcript is String ? transcript : null,
      ),
    );
    // Decline sah: non-ASCII transcript keeps Dart trim. POST already
    // sent: PlanError propagates, never auto-retry.
    if (plan.isEmpty) {
      final plain =
          transcript is! String ||
          transcript.codeUnits.every((unit) => unit <= 127);
      if (plain) {
        throw VoiceTranscriptionPlanError('voice declined plain input');
      }
    } else if (plan.length != 1 || plan.single != (want ?? '')) {
      throw VoiceTranscriptionPlanError('voice result mismatch');
    }
    if (want == null) throw const VoiceTranscriptionException();
    return want;
  } on VoiceTranscriptionPlanError {
    rethrow;
  } on VoiceTranscriptionException {
    rethrow;
  } catch (_) {
    // Never surface response bodies: provider errors can contain private data.
    // In particular, do not fall back to an external STT service or auto-retry.
    throw const VoiceTranscriptionException();
  }
}

class VoiceTranscriptionException implements Exception {
  const VoiceTranscriptionException();
}
