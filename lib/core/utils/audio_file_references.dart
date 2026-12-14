import '../../src/rust/api/audio_refs.dart' as rust_audio_refs;
import 'attachment_types.dart';
import 'media_tags.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class AudioRefsPlanError extends StateError {
  AudioRefsPlanError(super.message);
}

T _audioRefsPlan<T>(T Function() call) {
  try {
    return call();
  } on AudioRefsPlanError {
    rethrow;
  } catch (err) {
    throw AudioRefsPlanError('plan failed: $err');
  }
}

/// Prompt `@file:` lines are gateway references, never client-local paths.
/// Keep their full paths rather than reconstructing one from a display name.
List<MediaTagRef> audioPromptFileRefs(String text) {
  final plan = _audioRefsPlan(
    () => rust_audio_refs.audioPromptFileRefsPlan(text: text),
  );
  // Decline sah: non-ASCII text or a path with URI-unsafe characters.
  if (plan.length == 1 && plan.single.isEmpty) {
    final unsafe = RegExp(r'[\s%?#\[\]<>"^{|}]');
    var trigger = text.codeUnits.any((unit) => unit > 127);
    if (!trigger) {
      for (final line in text.split('\n')) {
        final match = RegExp(r'^\s*@file:(\S.*)$').firstMatch(line);
        if (match == null) continue;
        var path = match.group(1)!.trim();
        if (path.length > 1 && path.startsWith('`') && path.endsWith('`')) {
          path = path.substring(1, path.length - 1);
        }
        if (unsafe.hasMatch(path)) trigger = true;
      }
    }
    if (!trigger) throw AudioRefsPlanError('refs declined plain input');
    return _dartAudioPromptFileRefs(text);
  }
  final want = [for (final ref in _dartAudioPromptFileRefs(text)) ref.path];
  if (plan.length != want.length ||
      plan.asMap().entries.any((e) => e.value != want[e.key])) {
    throw AudioRefsPlanError('refs plan mismatch');
  }
  return plan.map((path) => MediaTagRef(path: path)).toList(growable: false);
}

List<MediaTagRef> _dartAudioPromptFileRefs(String text) {
  final refs = <String, MediaTagRef>{};
  for (final line in text.split('\n')) {
    final match = RegExp(r'^\s*@file:(\S.*)$').firstMatch(line);
    if (match == null) continue;
    var path = match.group(1)!.trim();
    if (path.length > 1 && path.startsWith('`') && path.endsWith('`')) {
      path = path.substring(1, path.length - 1);
    }
    final scheme = Uri.tryParse(path)?.scheme ?? '';
    if (scheme.isNotEmpty && !RegExp(r'^[A-Za-z]:[/\\]').hasMatch(path)) {
      continue;
    }
    if (path.contains(RegExp(r'[\x00-\x1f\x7f]'))) continue;
    final ref = MediaTagRef(path: path);
    if (attachmentIsAudio(ref.extension)) refs[path] = ref;
  }
  return refs.values.toList(growable: false);
}
