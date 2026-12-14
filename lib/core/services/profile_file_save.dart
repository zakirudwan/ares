import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../src/rust/api/profile_memory.dart' as rust_profile;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ProfileFileSavePlanError extends StateError {
  ProfileFileSavePlanError(super.message);
}

T _profileSavePlan<T>(T Function() call) {
  try {
    return call();
  } on ProfileFileSavePlanError {
    rethrow;
  } catch (err) {
    throw ProfileFileSavePlanError('plan failed: $err');
  }
}

int _savePlan(bool hasPath) {
  final want = Platform.isLinux ? (hasPath ? 3 : 1) : 0;
  final plan = _profileSavePlan(
    () => rust_profile.profileSavePlan(
      isLinux: Platform.isLinux,
      hasPath: hasPath,
    ),
  );
  if (plan != want) {
    throw ProfileFileSavePlanError('save plan mismatch: $plan');
  }
  return want;
}

/// file_picker 10.3.3 writes supplied bytes on mobile, Windows and macOS.
/// Its Linux XDG implementation only returns the user-selected destination.
Future<String?> saveProfileFile({
  required String title,
  required String filename,
  required Uint8List bytes,
  required void Function() check,
}) async {
  check();
  // Validate both plan shapes before the picker opens.
  final omitBytes = (_savePlan(false) & 1) != 0;
  final writeAfter = (_savePlan(true) & 2) != 0;
  final path = await FilePicker.saveFile(
    dialogTitle: title,
    fileName: filename,
    bytes: omitBytes ? null : bytes,
  );
  check();
  if (path != null && writeAfter) {
    await writeSelectedProfileFile(path, bytes, check);
  }
  return path;
}

/// Stage the sensitive file privately and replace only the path selected in
/// the native save panel. Never follow a destination symlink, leave a partial
/// backup, or fall back to another folder when the portal refuses the write.
Future<void> writeSelectedProfileFile(
  String path,
  Uint8List bytes,
  void Function() check,
) async {
  final destination = File(path);
  final type = await FileSystemEntity.type(path, followLinks: false);
  final want = !destination.isAbsolute || bytes.isEmpty
      ? 1
      : type != FileSystemEntityType.file &&
            type != FileSystemEntityType.notFound
      ? 2
      : 0;
  final code = _profileSavePlan(
    () => rust_profile.profileDestinationCode(
      isAbsolute: destination.isAbsolute,
      bytesEmpty: bytes.isEmpty,
      typeCode: type == FileSystemEntityType.file
          ? 0
          : type == FileSystemEntityType.notFound
          ? 1
          : 2,
    ),
  );
  if (code != want) {
    throw ProfileFileSavePlanError('destination mismatch: $code');
  }
  if (code == 1) {
    throw const FileSystemException('Invalid archive destination');
  }
  if (code == 2) {
    throw const FileSystemException('Choose a regular file');
  }
  check();
  final temp = await destination.parent.createTemp('.ares-save-');
  try {
    final stage = await File('${temp.path}/archive').create(exclusive: true);
    final mode = await Process.run('/bin/chmod', ['600', stage.path]);
    if (mode.exitCode != 0) {
      throw const FileSystemException(
        'Private archive permissions unavailable',
      );
    }
    check();
    await stage.writeAsBytes(bytes, flush: true);
    if (await stage.length() != bytes.length) {
      throw const FileSystemException('Incomplete archive');
    }
    check();
    await stage.rename(path);
  } finally {
    await temp.delete(recursive: true);
  }
}
