import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../src/rust/api/profile_memory.dart' as rust_profile;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustProfileInitStarted = false;

void _noteRustProfileFailure() {
  if (!_rustProfileInitStarted) {
    _rustProfileInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

int? _savePlan(bool hasPath) {
  try {
    return rust_profile.profileSavePlan(
      isLinux: Platform.isLinux,
      hasPath: hasPath,
    );
  } catch (_) {
    _noteRustProfileFailure();
    return null;
  }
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
  final path = await FilePicker.saveFile(
    dialogTitle: title,
    fileName: filename,
    bytes: ((_savePlan(false) ?? (Platform.isLinux ? 1 : 0)) & 1) != 0
        ? null
        : bytes,
  );
  check();
  if (((_savePlan(path != null) ?? (path != null && Platform.isLinux ? 2 : 0)) &
          2) !=
      0) {
    await writeSelectedProfileFile(path!, bytes, check);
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
  int? code;
  try {
    code = rust_profile.profileDestinationCode(
      isAbsolute: destination.isAbsolute,
      bytesEmpty: bytes.isEmpty,
      typeCode: type == FileSystemEntityType.file
          ? 0
          : type == FileSystemEntityType.notFound
          ? 1
          : 2,
    );
  } catch (_) {
    _noteRustProfileFailure();
  }
  code ??= !destination.isAbsolute || bytes.isEmpty
      ? 1
      : type != FileSystemEntityType.file &&
            type != FileSystemEntityType.notFound
      ? 2
      : 0;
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
