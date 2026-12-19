import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/attachment_controller.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

/// Refuses the in-memory read (as the 25 MiB preview cap would) and streams
/// [content] to disk instead, or fails with [streamError].
class _Streaming implements RemoteFilesDataSource, RemoteFileStreamingSource {
  _Streaming(this.content, {this.streamError});
  final List<int> content;
  final Object? streamError;
  var streams = 0;
  int? seenMaxBytes;

  @override
  Future<RemoteFileDownload> download(String path) async =>
      throw const DownloadSizeLimitException();

  @override
  Future<String?> downloadToFile(
    String path,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
    int? maxBytes,
  }) async {
    streams++;
    seenMaxBytes = maxBytes;
    if (streamError case final error?) throw error;
    await target.writeAsBytes(content, flush: true);
    onProgress?.call(content.length, content.length);
    return path.split('/').last;
  }

  @override
  Future<RemoteDirectory> defaultDirectory() => throw UnimplementedError();
  @override
  Future<List<RemoteFileEntry>> listDirectory(String path) =>
      throw UnimplementedError();
  @override
  Future<RemoteTextPreview> readText(String path) => throw UnimplementedError();
}

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('large-attachment-test-');
    PathProviderPlatform.instance = _Paths(temp.path);
  });
  tearDown(() async {
    // Cleanup the code under test does may already have removed it.
    try {
      await temp.delete(recursive: true);
    } on FileSystemException {
      // Already gone.
    }
  });

  test('download budget for Save and Share is 1 GiB', () {
    expect(maxLargeAttachmentBytes, 1024 * 1024 * 1024);
    expect(maxAttachmentDownloadBytes, lessThan(maxLargeAttachmentBytes));
  });

  test('a delivery over the preview cap streams to disk for Save', () async {
    final files = _Streaming(utf8.encode('big file body'));
    File? saved;
    String? savedContent;
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/out/video.mp4'),
      filesClient: () => files,
      fileSaveHandler: ({required file, required ref}) async {
        saved = file;
        savedContent = await file.readAsString();
        return 'content://saved/video.mp4';
      },
    );
    await controller.save(dialogTitle: 'Save');
    expect(files.streams, 1);
    expect(savedContent, 'big file body');
    expect(controller.feedback, AttachmentFeedback.saved);
    expect(saved!.path, startsWith(temp.path));
    controller.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await saved!.exists(), isFalse);
  });

  test('iOS controller streams the full save budget (native saver)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final files = _Streaming(utf8.encode('big file body'));
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/out/video.mp4'),
      filesClient: () => files,
      fileSaveHandler: ({required file, required ref}) async =>
          'content://saved/video.mp4',
    );
    addTearDown(controller.dispose);
    await controller.save(dialogTitle: 'Save');
    expect(files.streams, 1);
    expect(
      files.seenMaxBytes,
      isNull,
      reason: 'native iOS saver exports the cached file; no 25 MiB cap',
    );
    expect(controller.feedback, AttachmentFeedback.saved);
    debugDefaultTargetPlatformOverride = null;
  });

  test('a streamed delivery is shared by file and reused', () async {
    final files = _Streaming(Uint8List(64));
    final shared = <String>[];
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/out/archive.zip'),
      filesClient: () => files,
      fileShareHandler:
          ({required file, required ref, required isCurrent}) async {
            shared.add(file.path);
          },
    );
    await controller.share();
    await controller.share();
    expect(shared, hasLength(2));
    expect(shared.first, shared.last);
    expect(files.streams, 1);
    controller.dispose();
  });

  test('a delivery over 1 GiB says only the dashboard can fetch it', () async {
    final files = _Streaming(
      const [],
      streamError: const DownloadSizeLimitException(),
    );
    var saves = 0;
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/out/huge.iso'),
      filesClient: () => files,
      fileSaveHandler: ({required file, required ref}) async {
        saves++;
        return 'x';
      },
    );
    await controller.save(dialogTitle: 'Save');
    expect(saves, 0);
    expect(controller.feedback, AttachmentFeedback.overPhoneLimit);
    controller.dispose();
  });

  group('dashboard streaming', () {
    late HttpServer server;
    late DashboardClient client;
    final uploads = <Map<String, Object?>>[];
    setUp(() async {
      uploads.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/api/fs/download') {
          if (request.uri.queryParameters['path'] == '/big') {
            request.response.contentLength = 2048;
            request.response.add(Uint8List(2048));
          } else {
            request.response.add(utf8.encode('hello world'));
          }
          await request.response.close();
          return;
        }
        if (request.uri.path == '/api/files/upload-stream') {
          final type = request.headers.contentType!;
          final body = await request.fold<List<int>>(
            [],
            (all, chunk) => all..addAll(chunk),
          );
          final text = latin1.decode(body);
          final boundary = type.parameters['boundary']!;
          String field(String name) => RegExp(
            'name="$name"\r\n\r\n(.*?)\r\n--$boundary',
            dotAll: true,
          ).firstMatch(text)!.group(1)!;
          uploads.add({
            'type': type.mimeType,
            'length': request.headers.contentLength,
            'received': body.length,
            'path': field('path'),
            'overwrite': field('overwrite'),
            'file': RegExp(
              'filename="([^"]*)"\r\nContent-Type: ([^\r]*)\r\n\r\n(.*)\r\n--$boundary--',
              dotAll: true,
            ).firstMatch(text)!.groups([1, 2, 3]),
          });
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'path': field('path')}));
          await request.response.close();
          return;
        }
        request.response.statusCode = 404;
        await request.response.close();
      });
      client = DashboardClient(
        host: '127.0.0.1',
        port: server.port,
        proxied: true,
      );
    });
    tearDown(() async {
      client.close();
      await server.close(force: true);
    });

    test('a download streams into a file', () async {
      final target = File('${temp.path}/out.txt');
      final progress = <int>[];
      await client.apiDownloadToFile(
        'fs/download',
        target,
        queryParameters: {'path': '/small'},
        maxBytes: 1024,
        onProgress: (received, _) => progress.add(received),
      );
      expect(await target.readAsString(), 'hello world');
      expect(progress.last, 11);
    });

    test('a download over its budget leaves no partial file', () async {
      final target = File('${temp.path}/big.bin');
      await expectLater(
        client.apiDownloadToFile(
          'fs/download',
          target,
          queryParameters: {'path': '/big'},
          maxBytes: 1024,
        ),
        throwsA(isA<DownloadSizeLimitException>()),
      );
      expect(await target.exists(), isFalse);
    });

    test('an upload goes as one streamed multipart form', () async {
      final source = File('${temp.path}/report.pdf');
      await source.writeAsString('PDF body');
      final sent = <int>[];
      final res = await client.apiUploadStream(
        source,
        targetPath: '/home/me/.ares-uploads/abc/report.pdf',
        filename: 'report.pdf',
        mimeType: 'application/pdf',
        onProgress: (bytes, total) => sent.add(bytes),
      );
      expect(res.statusCode, 200);
      final upload = uploads.single;
      expect(upload['type'], 'multipart/form-data');
      expect(upload['length'], upload['received']);
      expect(upload['path'], '/home/me/.ares-uploads/abc/report.pdf');
      expect(upload['overwrite'], 'false');
      expect(upload['file'], ['report.pdf', 'application/pdf', 'PDF body']);
      expect(sent.last, 8);
    });
  });

  test('upload names stay one safe path segment', () {
    expect(ngSafeUploadName('../../etc/passwd'), 'passwd');
    expect(ngSafeUploadName(r'C:\Users\me\$HOME%x.txt'), 'HOMEx.txt');
    expect(ngSafeUploadName('  .hidden. '), 'hidden');
    expect(ngSafeUploadName('NUL.txt'), '_NUL.txt');
    expect(ngSafeUploadName('com1'), '_com1');
    expect(ngSafeUploadName(''), 'attachment');
    expect(ngSafeUploadName('a' * 300).length, 200);
    expect(ngSafeUploadName('foto \u{1f600}.jpg'), 'foto \u{1f600}.jpg');
    expect(ngSafeUploadName('caf\u{e9}.txt'), 'caf\u{e9}.txt');
    expect(ngSafeUploadName('COM0'), 'COM0');
    expect(ngSafeUploadName('COM10'), 'COM10');
    expect(ngSafeUploadName('aux.tar.gz'), '_aux.tar.gz');
    // A 200-unit cut splitting a surrogate pair matches Dart units.
    final split = ngSafeUploadName('${'a' * 199}\u{1f600}b');
    expect(split.length, 200);
    expect(split.codeUnits.last, 0xd83d);
  });

  group('shared saver fallback', () {
    const missingChannel = MethodChannel('hermes-test/missing-saver');
    setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

    test('desktop MissingPlugin falls back to picker + atomic copy', () async {
      final source = File('${temp.path}/cached.bin')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final destination = '${temp.path}/chosen.bin';
      File(destination).writeAsStringSync('old contents');
      final picked = <String>[];
      final result = await saveCachedFileToDestination(
        file: source,
        filename: 'cached.bin',
        dialogTitle: 'Save cached.bin',
        platform: TargetPlatform.linux,
        channel: missingChannel,
        pickDestination:
            ({required dialogTitle, required fileName, bytes}) async {
              picked.add('$dialogTitle|$fileName|${bytes?.length}');
              return destination;
            },
      );
      expect(result, destination);
      expect(picked, ['Save cached.bin|cached.bin|null']);
      expect(await File(destination).readAsBytes(), [1, 2, 3, 4]);
      // No temp residue in the destination directory.
      expect(
        temp.listSync().where((e) => e.path.contains('.hermes-save-')),
        isEmpty,
      );
    });

    test('desktop picker cancel returns null, destination untouched', () async {
      final source = File('${temp.path}/cached.bin')..writeAsBytesSync([9]);
      final result = await saveCachedFileToDestination(
        file: source,
        filename: 'cached.bin',
        platform: TargetPlatform.macOS,
        channel: missingChannel,
        pickDestination:
            ({required dialogTitle, required fileName, bytes}) async => null,
      );
      expect(result, isNull);
    });

    test('iOS over 25MiB refused honestly, picker never called', () async {
      final source = File('${temp.path}/huge.bin');
      final raf = await source.open(mode: FileMode.write);
      await raf.truncate(maxAttachmentDownloadBytes + 1);
      await raf.close();
      var picks = 0;
      await expectLater(
        saveCachedFileToDestination(
          file: source,
          filename: 'huge.bin',
          tooLargeMessage: 'too large message',
          platform: TargetPlatform.iOS,
          channel: missingChannel,
          pickDestination:
              ({required dialogTitle, required fileName, bytes}) async {
                picks++;
                return 'x';
              },
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'too large message',
          ),
        ),
      );
      expect(picks, 0);
      // Without a localized message: typed size-limit error.
      await expectLater(
        saveCachedFileToDestination(
          file: source,
          filename: 'huge.bin',
          platform: TargetPlatform.iOS,
          channel: missingChannel,
          pickDestination:
              ({required dialogTitle, required fileName, bytes}) async => 'x',
        ),
        throwsA(isA<DownloadSizeLimitException>()),
      );
    });

    test('iOS within budget goes through bytes picker', () async {
      final source = File('${temp.path}/small.bin')
        ..writeAsBytesSync([5, 6, 7]);
      Uint8List? seenBytes;
      final result = await saveCachedFileToDestination(
        file: source,
        filename: 'small.bin',
        platform: TargetPlatform.iOS,
        channel: missingChannel,
        pickDestination:
            ({required dialogTitle, required fileName, bytes}) async {
              seenBytes = bytes;
              return 'content://saved/small.bin';
            },
      );
      expect(result, 'content://saved/small.bin');
      expect(seenBytes, [5, 6, 7]);
    });

    test(
      'Android/Fuchsia missing channel rethrows, picker never called',
      () async {
        final source = File('${temp.path}/cached.bin')
          ..writeAsBytesSync([1, 2, 3]);
        for (final platform in [
          TargetPlatform.android,
          TargetPlatform.fuchsia,
        ]) {
          var picks = 0;
          await expectLater(
            saveCachedFileToDestination(
              file: source,
              filename: 'cached.bin',
              platform: platform,
              channel: missingChannel,
              pickDestination:
                  ({required dialogTitle, required fileName, bytes}) async {
                    picks++;
                    return 'content://saved/cached.bin';
                  },
            ),
            throwsA(isA<MissingPluginException>()),
            reason: '$platform must not File() a content URI',
          );
          expect(picks, 0);
        }
      },
    );

    test(
      'macOS sandbox: temp permission failure falls back to direct copy',
      () async {
        final source = File('${temp.path}/src.bin')
          ..writeAsBytesSync([10, 20, 30, 40, 50]);
        final destination = '${temp.path}/chosen.bin';
        File(destination).writeAsStringSync('previous contents, longer');
        // NSSavePanel grants the chosen file only: creating the temp
        // sibling is refused with EPERM.
        await copyFileAtomically(
          source,
          destination,
          createTempFile: (_) async => throw const FileSystemException(
            'Operation not permitted',
            null,
            OSError('Operation not permitted', 1),
          ),
        );
        expect(await File(destination).readAsBytes(), [10, 20, 30, 40, 50]);
        expect(
          temp.listSync().where((e) => e.path.contains('.hermes-save-')),
          isEmpty,
        );
        // Pre-cancelled direct copy never truncates the destination.
        await expectLater(
          copyFileAtomically(
            source,
            destination,
            isCancelled: () => true,
            createTempFile: (_) async => throw const FileSystemException(
              'Operation not permitted',
              null,
              OSError('Operation not permitted', 1),
            ),
          ),
          throwsA(isA<StateError>()),
        );
        expect(await File(destination).readAsBytes(), [10, 20, 30, 40, 50]);
      },
    );

    test('temp non-permission failure rethrows, destination untouched; '
        'direct-copy error is honest', () async {
      final source = File('${temp.path}/src.bin')..writeAsBytesSync([7, 8]);
      final destination = '${temp.path}/chosen.bin';
      File(destination).writeAsStringSync('previous good file');
      // ENOENT creating temp: no fallback, no silent overwrite.
      await expectLater(
        copyFileAtomically(
          source,
          destination,
          createTempFile: (_) async => throw const FileSystemException(
            'No such file or directory',
            null,
            OSError('No such file or directory', 2),
          ),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File(destination).readAsString(), 'previous good file');
      // Permission fallback into a missing directory: the direct
      // copy error propagates, not a fake success.
      await expectLater(
        copyFileAtomically(
          source,
          '${temp.path}/missing-dir/chosen.bin',
          createTempFile: (_) async => throw const FileSystemException(
            'Operation not permitted',
            null,
            OSError('Operation not permitted', 1),
          ),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('Windows backup swap: success and restore on swap failure', () async {
      final source = File('${temp.path}/src.bin')
        ..writeAsBytesSync([1, 3, 5, 7]);
      final destination = '${temp.path}/dest.bin';
      File(destination).writeAsStringSync('old');
      // Rename-over-existing refused once (Windows), then the swap
      // through the backup succeeds and the backup is cleaned.
      var tempRenames = 0;
      await copyFileAtomically(
        source,
        destination,
        renameFile: (from, to) async {
          if (from.path.contains('.hermes-save-') &&
              from.path.endsWith('.tmp') &&
              ++tempRenames == 1) {
            throw const FileSystemException(
              'Cannot create a file when that file already exists',
              null,
              OSError('File exists', 183),
            );
          }
          await from.rename(to);
        },
      );
      expect(await File(destination).readAsBytes(), [1, 3, 5, 7]);
      expect(
        temp.listSync().where((e) => e.path.contains('.hermes-save-')),
        isEmpty,
      );
      // Swap itself fails after the old file moved to backup: the
      // old file is restored byte-for-byte and the error propagates.
      File(destination).writeAsStringSync('previous good file');
      await expectLater(
        copyFileAtomically(
          source,
          destination,
          renameFile: (from, to) async {
            if (from.path.endsWith('.tmp')) {
              throw const FileSystemException(
                'Access is denied',
                null,
                OSError('Access is denied', 5),
              );
            }
            await from.rename(to);
          },
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File(destination).readAsString(), 'previous good file');
      expect(
        temp.listSync().where((e) => e.path.contains('.hermes-save-')),
        isEmpty,
      );
    });

    test(
      'atomic copy cancel/error leaves old file intact, no partial',
      () async {
        final source = File('${temp.path}/src.bin')
          ..writeAsBytesSync(List<int>.filled(100000, 3));
        final destination = '${temp.path}/dest.bin';
        File(destination).writeAsStringSync('previous good file');
        await expectLater(
          copyFileAtomically(source, destination, isCancelled: () => true),
          throwsA(isA<StateError>()),
        );
        expect(await File(destination).readAsString(), 'previous good file');
        expect(
          temp.listSync().where((e) => e.path.contains('.hermes-save-')),
          isEmpty,
        );
        // Success replaces atomically.
        await copyFileAtomically(source, destination);
        expect(await File(destination).length(), 100000);
        expect(
          temp.listSync().where((e) => e.path.contains('.hermes-save-')),
          isEmpty,
        );
      },
    );
  });
}
