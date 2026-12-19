import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/main.dart';
import 'package:hermes_android/src/rust/frb_generated.dart'
    show RustLib;
import 'package:integration_test/integration_test.dart';

/// Tier-3 smoke scaffold (see docs/test-gate-smoke-journal.md).
///
/// Asserts only that the production entry widget draws its first frame
/// without throwing. Deliberately no text assertions (locale/setup copy
/// is brittle) and no unbounded pumpAndSettle: startup may legitimately
/// sit on a progress indicator while preferences/Keystore load.
///
/// NOT YET RUN on an emulator or device: the authoring VM has no KVM or
/// Android SDK. Do not cite this as a passing device smoke test until a
/// device CI job executes it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // StartupApp.build calls into the Rust core (rust_mn) and main() is
    // the only production RustLib.init() site, so pumping StartupApp
    // directly must init first. No catch: a failed native load is a
    // real smoke failure, not a Dart-fallback degrade.
    await RustLib.init();
  });

  testWidgets('StartupApp draws first frame without exception', (
    tester,
  ) async {
    await tester.pumpWidget(const StartupApp());
    // Bounded pumps: let the first frame and the post-frame startup
    // kickoff run, but never wait indefinitely on async init.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(MaterialApp), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
