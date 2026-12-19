// Dormant leaf coverage for desktop runtime config/progress (cluster B).
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/desktop_local_runtime_config.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/hermes_install_progress.dart';

void main() {
  test('desktop runtime gate by platform and define', () {
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.windows), isTrue);
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.windows, define: 'false'), isFalse);
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.macOS), isFalse);
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.macOS, define: 'true'), isTrue);
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.android, define: 'true'), isFalse);
    expect(desktopLocalRuntimeEnabledFor(TargetPlatform.linux, isWeb: true), isFalse);
    expect(macLoopbackConnectOfferedFor(TargetPlatform.macOS), isTrue);
  });

  test('install progress only moves forward and caps below 1', () {
    expect(hermesInstallProgress(const []), 0);
    final mid = hermesInstallProgress(const ['prerequisites ok', 'downloading 50%']);
    expect(mid, greaterThan(0.06));
    expect(mid, lessThan(0.24));
    expect(hermesInstallProgress(const ['install complete']), 0.99);
  });
}
