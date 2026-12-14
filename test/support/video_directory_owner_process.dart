import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:hermes_android/core/services/attachment_video_file_ownership.dart';
import 'package:hermes_android/src/rust/frb_generated.dart' show RustLib;

Future<void> main(List<String> args) async {
  // Ownership decisions are Rust-only; this child process must load the
  // native core itself (flutter_test_config only covers the test process).
  if (args.first != 'probe') {
    final explicit = Platform.environment['HERMES_RUST_LIB'];
    if (explicit != null && explicit.isNotEmpty) {
      // Explicit library is authoritative, mirroring flutter_test_config:
      // a missing file or failed load throws, never falls through.
      if (!File(explicit).existsSync()) {
        throw StateError('explicit Rust library not found: $explicit');
      }
      await RustLib.init(externalLibrary: ExternalLibrary.open(explicit));
    } else {
      var loaded = false;
      for (final candidate in const [
        'rust/target/release/libares_rust.so',
        'rust/target/debug/libares_rust.so',
      ]) {
        if (!File(candidate).existsSync()) continue;
        try {
          await RustLib.init(externalLibrary: ExternalLibrary.open(candidate));
          loaded = true;
          break;
        } catch (_) {
          // Try the next candidate; fail loud below if none load.
        }
      }
      if (!loaded) {
        throw StateError('Rust library not found for ownership child process');
      }
    }
  }
  if (args.first == 'own') {
    final owner = await AttachmentVideoDirectoryOwner.create(
      Directory(args[1]),
    );
    await File(
      '${owner.directory.path}/attachment.mp4',
    ).writeAsBytes([1, 2, 3]);
    stdout.writeln(jsonEncode({'path': owner.directory.path, 'pid': pid}));
    // Retain the real process lock until the parent kills this process.
    await stdin.drain<void>();
  } else if (args.first == 'sweep') {
    await AttachmentVideoDirectoryOwner.sweep(Directory(args[1]));
    stdout.writeln('swept');
  } else if (args.first == 'probe') {
    final marker = await File(args[1]).open(mode: FileMode.append);
    try {
      await marker.lock(FileLock.exclusive);
      stdout.writeln('unlocked');
    } on FileSystemException {
      stdout.writeln('locked');
    } finally {
      await marker.close();
    }
  } else {
    throw ArgumentError('Unknown probe');
  }
}
