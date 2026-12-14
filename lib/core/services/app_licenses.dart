import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/profile_license.dart' as rust_license;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class AppLicensesPlanError extends StateError {
  AppLicensesPlanError(super.message);
}

T _licensesPlan<T>(T Function() call) {
  try {
    return call();
  } on AppLicensesPlanError {
    rethrow;
  } catch (err) {
    throw AppLicensesPlanError('plan failed: $err');
  }
}

bool _registered = false;

/// One licence-page entry for the native WebRTC libraries on every platform.
const _webrtc =
    'WebRTC (webrtc-sdk 150.7871.04 Android, iOS, macOS; '
    'libwebrtc m150.7871.07 Windows, Linux)';

const _notices = <String, String>{
  'LICENSE': 'Ares app (formerly Hermes Android)',
  'assets/fonts/OFL.txt': 'Cinzel',
  'assets/fonts/geist/OFL.txt': 'Geist and Geist Mono',
  'third_party/licenses/kyllene-MIT.txt':
      'Kyllene (NextGen design and connection model, source material)',
  'third_party/embedded-push-notice.md': 'embedded-fcm-distributor (3.1.0)',
  'third_party/embedded-push-relink.md': 'embedded-fcm-distributor (3.1.0)',
  'third_party/licenses/embedded-fcm-distributor-LGPL-2.1.txt':
      'embedded-fcm-distributor (3.1.0)',
  'third_party/NOTICE.md': 'Third-party source/build materials (scope)',
  'third_party/licenses/graphify-MIT.txt':
      'Graphify viewer template (source material)',
  'third_party/licenses/hermes-agent-MIT.txt':
      'Hermes Agent message templates (source material)',
  'third_party/licenses/flutter-BSD-3-Clause.txt':
      'Flutter iOS scaffold (source material)',
  'third_party/licenses/Apache-2.0.txt':
      'Gradle wrapper (Library build material)',
  'third_party/licenses/gradle-NOTICE.txt':
      'Gradle wrapper (Library build material)',
  // GPT-Live voice: the native WebRTC stack flutter_webrtc brings in.
  'third_party/webrtc/NOTICE.md': _webrtc,
  'third_party/licenses/webrtc-BSD-3-Clause.txt': _webrtc,
  'third_party/licenses/webrtc-PATENTS.txt': _webrtc,
  'third_party/licenses/webrtc-third-party-licenses.txt': _webrtc,
  'third_party/licenses/audioswitch-Apache-2.0.txt':
      'audioswitch (com.github.davidliu, Android)',
  'third_party/licenses/flutter_webrtc-NOTICE.txt':
      'flutter_webrtc (1.6.3) NOTICE',
  'third_party/licenses/Unicode-3.0.txt':
      'Unicode Character Database (Rust normalisation data)',
};

/// Adds local application and third-party notices without reading assets yet.
void registerAppLicenses({AssetBundle? assetBundle}) {
  if (_registered) return;
  // Validate plan exact before marking registered.
  _licenseEntries(_notices);
  _registered = true;

  LicenseRegistry.addLicense(() async* {
    final bundle = assetBundle ?? rootBundle;
    final entries = _licenseEntries(_notices);
    for (final notice in entries) {
      yield LicenseEntryWithLineBreaks([
        notice.value,
      ], await bundle.loadString(notice.key));
    }
  });
}

List<MapEntry<String, String>> _licenseEntries([Map<String, String>? notices]) {
  final plan = _licensesPlan(() => rust_license.licenseNoticesPlan());
  if (plan.isEmpty || plan.length.isOdd) {
    throw AppLicensesPlanError('license plan malformed');
  }
  final entries = [
    for (var i = 0; i < plan.length; i += 2) MapEntry(plan[i], plan[i + 1]),
  ];
  if (notices != null) {
    final want = notices.entries.toList();
    if (entries.length != want.length ||
        entries.asMap().entries.any(
          (e) =>
              e.value.key != want[e.key].key ||
              e.value.value != want[e.key].value,
        )) {
      throw AppLicensesPlanError('license plan mismatch');
    }
  }
  return entries;
}
