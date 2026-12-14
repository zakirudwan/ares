import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/android_share.dart' as rust_android_share;

/// Rust plan failed/malformed: fail loud. Decline (Unicode trim/lowercase)
/// stays Dart plain below.
final class AndroidSharePlanError extends StateError {
  AndroidSharePlanError(super.message);
}

T _sharePlan<T>(T Function() call) {
  try {
    return call();
  } catch (e) {
    throw AndroidSharePlanError('share plan failed: $e');
  }
}

String? _rustShareText(String raw) {
  {
    final plan = _sharePlan(() => rust_android_share.shareTextPlan(raw: raw));
    if (plan.length != 1) throw AndroidSharePlanError('text plan malformed');
    if (plan.first != '-1') {
      if (plan.first != raw.trim()) {
        throw AndroidSharePlanError('text plan malformed');
      }
      return plan.first.isEmpty ? null : plan.first;
    }
  }
  final text = raw.trim();
  return text.isEmpty ? null : text;
}

class AndroidSharedFile {
  final String path;
  final String name;
  final String mediaType;
  final int byteLength;

  const AndroidSharedFile({
    required this.path,
    required this.name,
    required this.mediaType,
    required this.byteLength,
  });

  factory AndroidSharedFile.fromMap(Map<Object?, Object?> map) {
    final byteLength = (map['byteLength'] as num?)?.toInt() ?? 0;
    {
      final plan = _sharePlan(
        () => rust_android_share.shareFilePlan(
          path: map['path'] as String? ?? '',
          name: map['name'] as String? ?? '',
          mediaType: map['mediaType'] as String? ?? '',
          hasMediaType: map['mediaType'] is String,
          byteLength: byteLength.toDouble(),
        ),
      );
      if (plan.length == 1 && plan.first != '-1') {
        throw AndroidSharePlanError('file plan malformed');
      }
      if (plan.length == 3) {
        final wantPath = (map['path'] as String? ?? '').trim();
        final wantName = (map['name'] as String? ?? '').trim();
        final wantMedia =
            (map['mediaType'] as String? ?? 'application/octet-stream').trim();
        if (plan[0] != wantPath ||
            plan[1] != wantName ||
            plan[2] != wantMedia ||
            wantPath.isEmpty ||
            wantName.isEmpty ||
            byteLength <= 0) {
          throw AndroidSharePlanError('file plan malformed');
        }
        return AndroidSharedFile(
          path: plan[0],
          name: plan[1],
          mediaType: plan[2],
          byteLength: byteLength,
        );
      }
      if (plan.isNotEmpty && plan.length != 1) {
        throw AndroidSharePlanError('file plan malformed');
      }
      if (plan.isEmpty) {
        final wantPath = (map['path'] as String? ?? '').trim();
        final wantName = (map['name'] as String? ?? '').trim();
        if (wantPath.isNotEmpty && wantName.isNotEmpty && byteLength > 0) {
          throw AndroidSharePlanError('file plan malformed');
        }
        // Dropped by the caller's validity filter either way; keep
        // the trimmed fields so direct callers see the same shape.
        return AndroidSharedFile(
          path: (map['path'] as String? ?? '').trim(),
          name: (map['name'] as String? ?? '').trim(),
          mediaType: (map['mediaType'] as String? ?? 'application/octet-stream')
              .trim(),
          byteLength: byteLength,
        );
      }
    }
    // Decline only: Unicode trim stays Dart plain.
    return AndroidSharedFile(
      path: (map['path'] as String? ?? '').trim(),
      name: (map['name'] as String? ?? '').trim(),
      mediaType: (map['mediaType'] as String? ?? 'application/octet-stream')
          .trim(),
      byteLength: byteLength,
    );
  }

  bool get isImage {
    {
      final code = _sharePlan(
        () => rust_android_share.shareIsImageCode(mediaType: mediaType),
      );
      if (code == 0 || code == 1) {
        if ((code == 1) != mediaType.toLowerCase().startsWith('image/')) {
          throw AndroidSharePlanError('image code malformed');
        }
        return code == 1;
      }
      if (code != -1) throw AndroidSharePlanError('image code malformed');
    }
    return mediaType.toLowerCase().startsWith('image/');
  }
}

class AndroidSharePayload {
  final String? text;
  final List<AndroidSharedFile> files;

  const AndroidSharePayload({this.text, this.files = const []});

  bool get isEmpty => (text == null || text!.isEmpty) && files.isEmpty;

  factory AndroidSharePayload.fromPlatform(Object? raw) {
    if (raw is String) {
      return AndroidSharePayload(text: _rustShareText(raw));
    }
    if (raw is! Map) return const AndroidSharePayload();
    final rawText = raw['text'] as String?;
    final textValue = rawText == null ? null : _rustShareText(rawText);
    final rawFiles = raw['files'];
    final files = rawFiles is List
        ? rawFiles
              .whereType<Map>()
              .map(
                (file) => AndroidSharedFile.fromMap(
                  file.map(
                    (key, value) => MapEntry<Object?, Object?>(key, value),
                  ),
                ),
              )
              .where(
                (file) =>
                    file.path.isNotEmpty &&
                    file.name.isNotEmpty &&
                    file.byteLength > 0,
              )
              .toList(growable: false)
        : const <AndroidSharedFile>[];
    return AndroidSharePayload(text: textValue, files: files);
  }
}

/// Receives text, URLs, images, and files sent through Android share intents.
class AndroidShareIntentService {
  static const channelName = 'com.hermesagent.hermes_android/share';
  static const _channel = MethodChannel(channelName);

  final ValueNotifier<AndroidSharePayload?> pendingShare =
      ValueNotifier<AndroidSharePayload?>(null);

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    try {
      _publish(await _channel.invokeMethod<Object?>('getInitialShare'));
    } on AndroidSharePlanError {
      _initialized = false;
      _channel.setMethodCallHandler(null);
      rethrow;
    } on MissingPluginException {
      // Non-Android hosts have no share-intent bridge.
    } on PlatformException {
      // Share capture is optional: a native bridge failure must not strand
      // startup. Keep the handler installed so later warm shares still work.
    }
  }

  AndroidSharePayload? takePendingShare() {
    final value = pendingShare.value;
    pendingShare.value = null;
    return value;
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    final methodCode = _sharePlan(
      () => rust_android_share.shareMethodCode(method: call.method),
    );
    final wantMethod =
        (call.method == 'sharePayload' || call.method == 'shareText') ? 1 : 0;
    if (methodCode != wantMethod) {
      throw AndroidSharePlanError('method code malformed');
    }
    if (methodCode == 1) _publish(call.arguments);
  }

  void _publish(Object? raw) {
    final payload = AndroidSharePayload.fromPlatform(raw);
    if (payload.isEmpty) return;
    pendingShare.value = payload;
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    pendingShare.dispose();
  }
}
