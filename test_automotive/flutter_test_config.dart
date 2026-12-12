import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:hermes_android/src/rust/frb_generated.dart' show RustLib;

/// Rust-only decision modules (jalur cepat) have no Dart fallback, so unit
/// tests that drive them need the native core loaded. Load it when a built
/// library is present (CI builds it; locally `cargo build --release` in
/// rust/); when absent, fallback modules still degrade and Rust-only tests
/// fail loudly instead of silently proving the Dart original.
///
/// An explicit library (the live harness's HERMES_LIVE_RUST_LIB define or
/// the HERMES_RUST_LIB env) is authoritative: a missing file or a failed
/// load throws, so evidence can never silently come from another library.
/// Implicit candidates prefer the release build and fall through on failure.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  const defined = String.fromEnvironment('HERMES_LIVE_RUST_LIB');
  final explicit = defined.isNotEmpty
      ? defined
      : Platform.environment['HERMES_RUST_LIB'];
  if (explicit != null && explicit.isNotEmpty) {
    if (!File(explicit).existsSync()) {
      throw StateError('explicit Rust library not found: $explicit');
    }
    await RustLib.init(externalLibrary: ExternalLibrary.open(explicit));
    await testMain();
    return;
  }
  // Release first: perf-budget tests must measure the shipped core,
  // not a newer debug build that happens to sit beside it.
  final candidates = [
    'rust/target/release/libares_rust.so',
    'rust/target/debug/libares_rust.so',
  ].map(File.new).where((f) => f.existsSync()).toList();
  for (final candidate in candidates) {
    try {
      await RustLib.init(externalLibrary: ExternalLibrary.open(candidate.path));
      break;
    } catch (_) {
      // Stale or incompatible build: try the next candidate. If none load,
      // fallback modules degrade and Rust-only tests throw the real error.
    }
  }
  await testMain();
}
