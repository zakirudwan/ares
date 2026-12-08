import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../src/rust/api/config_backup_io.dart' as rust_backup_io;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/service_strings.dart';
import 'config_backup.dart';
import 'config_backup_service.dart';
import 'connection_manager.dart';

bool _rustBackupIoInitStarted = false;

void _noteRustBackupIoFailure() {
  if (!_rustBackupIoInitStarted) {
    _rustBackupIoInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Platform-facing half of the backup feature: picking files, writing the
/// export, and handing it to the share sheet.
///
/// Kept apart from [ConfigBackupService] so the pure logic stays testable, and
/// shared by both entry points — the connection list (needed on a fresh
/// install, where Settings is unreachable) and the Settings screen.
class ConfigBackupIo {
  final ConnectionManager connectionManager;

  ConfigBackupIo({required this.connectionManager});

  ConfigBackupService get _service => ConfigBackupService(
    connectionManager: connectionManager,
    preferences: connectionManager.prefs,
  );

  Future<String> exportEncrypted(String passphrase) async {
    String appVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      try {
        appVersion = rust_backup_io.backupAppVersion(
          version: info.version,
          build: info.buildNumber,
          ok: true,
        );
      } catch (_) {
        _noteRustBackupIoFailure();
        appVersion = '${info.version}+${info.buildNumber}';
      }
    } catch (_) {
      try {
        appVersion = rust_backup_io.backupAppVersion(
          version: '',
          build: '',
          ok: false,
        );
      } catch (_) {
        _noteRustBackupIoFailure();
        appVersion = 'unknown';
      }
    }
    final backup = await _service.export(appVersion: appVersion);
    return ConfigBackupCodec.encrypt(backup, passphrase: passphrase);
  }

  /// Writes the encrypted backup to a temp file and offers it to the share
  /// sheet. Returns the file name, or null when the user dismisses the sheet.
  Future<String?> deliverExport(String contents) async {
    final iso = DateTime.now().toIso8601String();
    String stamp;
    try {
      stamp = rust_backup_io.backupStamp(iso: iso);
    } catch (_) {
      _noteRustBackupIoFailure();
      stamp = iso.replaceAll(':', '-').split('.').first;
    }
    final directory = await getTemporaryDirectory();
    // Purge previous export files before writing a new one: the share
    // sheet gives no completion signal we can trust for deletion, so the
    // next export is the safe cleanup point. Without this, every export
    // left an encrypted copy of all secrets in the cache forever.
    try {
      for (final stale in directory.listSync()) {
        int? staleCode;
        if (stale is File) {
          try {
            staleCode = rust_backup_io.backupStaleCode(path: stale.path);
          } catch (_) {
            _noteRustBackupIoFailure();
          }
        }
        if (stale is File &&
            (staleCode == 1 ||
                (staleCode == null &&
                    stale.path.contains('/hermes-config-') &&
                    stale.path.endsWith('.json')))) {
          try {
            stale.deleteSync();
          } catch (_) {
            // A file still held by the share sheet stays; next round gets it.
          }
        }
      }
    } catch (_) {
      // Cleanup is best-effort; the export itself must not fail on it.
    }
    String fileName;
    try {
      fileName = rust_backup_io.backupFileName(stamp: stamp);
    } catch (_) {
      _noteRustBackupIoFailure();
      fileName = 'hermes-config-$stamp.json';
    }
    final file = File('${directory.path}/$fileName');
    await file.writeAsString(contents, flush: true);

    final result = await SharePlus.instance.share(
      ShareParams(
        subject: serviceStrings.rel_svc_backup_share_subject,
        files: <XFile>[XFile(file.path, mimeType: 'application/json')],
      ),
    );
    int? dismissedCode;
    try {
      dismissedCode = rust_backup_io.backupDismissedCode(
        statusName: result.status.name,
      );
    } catch (_) {
      _noteRustBackupIoFailure();
    }
    if (dismissedCode == 1 ||
        (dismissedCode == null &&
            result.status == ShareResultStatus.dismissed)) {
      return null;
    }
    return file.uri.pathSegments.last;
  }

  Future<String?> pickBackupFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    final picked = result?.files.firstOrNull;
    if (picked == null) return null;

    final bytes = picked.bytes;
    if (bytes != null) return utf8.decode(bytes, allowMalformed: true);
    final path = picked.path;
    if (path == null) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_selected_file_unreadable,
      );
    }
    return File(path).readAsString();
  }

  Future<ConfigImportResult> importEncrypted(
    String contents,
    String passphrase,
    ConfigImportMode mode,
  ) async {
    final backup = await ConfigBackupCodec.decrypt(
      contents,
      passphrase: passphrase,
    );
    return _service.import(backup, mode: mode);
  }
}
