import 'dart:convert';
import 'dart:io';

import '../../src/rust/api/voice_legal.dart' as rust_voice;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../parked_automotive.dart';
import 'connection_manager.dart';


bool _rustVoiceInitStarted = false;

void _noteRustVoiceFailure() {
  if (!_rustVoiceInitStarted) {
    _rustVoiceInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _voiceSizeOk(int size) {
  try {
    return rust_voice.voiceSizeOk(size: size.toDouble());
  } catch (_) {
    _noteRustVoiceFailure();
  }
  return size != 0 && size <= 6 * 1024 * 1024;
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
    try {
      final plan = rust_voice.voiceResultPlan(
        ok: result['ok'] == true,
        transcript: transcript is String ? transcript : null,
      );
      if (plan.isNotEmpty) {
        if (plan.single.isEmpty) {
          throw const VoiceTranscriptionException();
        }
        return plan.single;
      }
    } on VoiceTranscriptionException {
      rethrow;
    } catch (_) {
      _noteRustVoiceFailure();
    }
    if (result['ok'] != true ||
        transcript is! String ||
        transcript.trim().isEmpty) {
      throw const VoiceTranscriptionException();
    }
    return transcript.trim();
  } catch (_) {
    // Never surface response bodies: provider errors can contain private data.
    // In particular, do not fall back to an external STT service or auto-retry.
    throw const VoiceTranscriptionException();
  }
}

class VoiceTranscriptionException implements Exception {
  const VoiceTranscriptionException();
}
