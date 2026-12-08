import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/android_share.dart' as rust_android_share;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustAndroidShareInitStarted = false;

void _noteRustAndroidShareFailure() {
  if (!_rustAndroidShareInitStarted) {
    _rustAndroidShareInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

String? _rustShareText(String raw) {
  try {
    final plan = rust_android_share.shareTextPlan(raw: raw);
    if (plan.length == 1 && plan.first != '-1') {
      return plan.first.isEmpty ? null : plan.first;
    }
  } catch (_) {
    _noteRustAndroidShareFailure();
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
    try {
      final plan = rust_android_share.shareFilePlan(
        path: map['path'] as String? ?? '',
        name: map['name'] as String? ?? '',
        mediaType: map['mediaType'] as String? ?? '',
        hasMediaType: map['mediaType'] is String,
        byteLength: byteLength.toDouble(),
      );
      if (plan.length == 3) {
        return AndroidSharedFile(
          path: plan[0],
          name: plan[1],
          mediaType: plan[2],
          byteLength: byteLength,
        );
      }
      if (plan.isEmpty) {
        // Dropped by the caller's validity filter either way; keep
        // the trimmed fields so direct callers see the same shape.
        return AndroidSharedFile(
          path: (map['path'] as String? ?? '').trim(),
          name: (map['name'] as String? ?? '').trim(),
          mediaType:
              (map['mediaType'] as String? ?? 'application/octet-stream')
                  .trim(),
          byteLength: byteLength,
        );
      }
    } catch (_) {
      _noteRustAndroidShareFailure();
    }
    return AndroidSharedFile(
      path: (map['path'] as String? ?? '').trim(),
      name: (map['name'] as String? ?? '').trim(),
      mediaType: (map['mediaType'] as String? ?? 'application/octet-stream')
          .trim(),
      byteLength: byteLength,
    );
  }

  bool get isImage {
    try {
      final code = rust_android_share.shareIsImageCode(mediaType: mediaType);
      if (code >= 0) return code == 1;
    } catch (_) {
      _noteRustAndroidShareFailure();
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
    return AndroidSharePayload(
      text: textValue,
      files: files,
    );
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
    int? methodCode;
    try {
      methodCode = rust_android_share.shareMethodCode(method: call.method);
    } catch (_) {
      _noteRustAndroidShareFailure();
    }
    if (methodCode == 1 ||
        (methodCode == null &&
            (call.method == 'sharePayload' || call.method == 'shareText'))) {
      _publish(call.arguments);
    }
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
