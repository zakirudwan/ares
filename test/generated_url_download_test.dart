import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _StreamClient extends http.BaseClient {
  _StreamClient(this.handler);
  final Future<http.StreamedResponse> Function(http.BaseRequest) handler;
  int closes = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
  @override
  void close() => closes++;
}

RemoteFilesClient _client(http.Client urls, {int limit = 4}) =>
    RemoteFilesClient(
      dashboard: DashboardClient(
        host: 'gateway.example',
        proxied: true,
        httpClient: MockClient(
          (request) async =>
              throw StateError('URL delivery must never contact Dashboard'),
        ),
      ),
      profile: 'work',
      sessionId: 'stored-session',
      maxDownloadBytes: limit,
      urlHttpClient: urls,
    );

void main() {
  test(
    'URL-only image fetch sends no gateway credentials or cookies',
    () async {
      final requests = <http.BaseRequest>[];
      final urls = _StreamClient((request) async {
        requests.add(request);
        expect(request.headers, isEmpty);
        expect(request.followRedirects, isFalse);
        return http.StreamedResponse(Stream.value([1, 2, 3]), 200);
      });
      final files = _client(urls);
      final result = await files.download(
        'https://cdn.example/chart.png?signature=example',
      );
      expect(
        requests.single.url.toString(),
        'https://cdn.example/chart.png?signature=example',
      );
      expect(result.filename, 'chart.png');
      expect(result.bytes, [1, 2, 3]);
      files.close();
      files.close();
      expect(urls.closes, 1);
    },
  );

  test('validates every redirect and never sends an HTTP downgrade', () async {
    final requests = <Uri>[];
    final files = _client(
      _StreamClient((request) async {
        requests.add(request.url);
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'http://untrusted.example/image.png'},
        );
      }),
    );
    addTearDown(files.close);
    await expectLater(
      files.download('https://cdn.example/image.png'),
      throwsFormatException,
    );
    expect(requests.map((uri) => uri.scheme), ['https']);
  });

  test('follows bounded HTTPS redirects without authentication', () async {
    final paths = <String>[];
    final files = _client(
      _StreamClient((request) async {
        expect(request.headers, isEmpty);
        paths.add(request.url.path);
        return request.url.path == '/original.png'
            ? http.StreamedResponse(
                const Stream.empty(),
                307,
                headers: {'location': '/final.png'},
              )
            : http.StreamedResponse(Stream.value([8]), 200);
      }),
    );
    addTearDown(files.close);
    final result = await files.download('https://cdn.example/original.png');
    expect(paths, ['/original.png', '/final.png']);
    expect(result.filename, 'original.png');
    expect(result.bytes, [8]);
  });

  test('redirect loops have a fixed request budget', () async {
    var requests = 0;
    final files = _client(
      _StreamClient((request) async {
        requests++;
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': '/loop.png'},
        );
      }),
    );
    addTearDown(files.close);
    await expectLater(
      files.download('https://cdn.example/loop.png'),
      throwsFormatException,
    );
    expect(requests, 4);
  });

  test(
    'rejects plaintext or embedded URL credentials before request',
    () async {
      var requests = 0;
      final files = _client(
        _StreamClient((request) async {
          requests++;
          throw StateError('should not send');
        }),
      );
      addTearDown(files.close);
      for (final url in [
        'http://cdn.example/image.png',
        'https://user:password@cdn.example/image.png',
      ]) {
        await expectLater(files.download(url), throwsFormatException);
      }
      expect(requests, 0);
    },
  );

  test('enforces the streaming budget without a Content-Length', () async {
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    final files = _client(
      _StreamClient((_) async => http.StreamedResponse(body.stream, 200)),
    );
    addTearDown(files.close);
    final download = files.download('https://cdn.example/large.png');
    final assertion = expectLater(
      download,
      throwsA(isA<DownloadSizeLimitException>()),
    );
    body.add([1, 2, 3]);
    body.add([4, 5]);
    await assertion;
    expect(cancelled, isTrue);
    await body.close();
  });

  test('rejects oversize announced length before consuming bytes', () async {
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    final files = _client(
      _StreamClient(
        (_) async => http.StreamedResponse(body.stream, 200, contentLength: 5),
      ),
    );
    addTearDown(files.close);
    await expectLater(
      files.download('https://cdn.example/large.png'),
      throwsA(isA<DownloadSizeLimitException>()),
    );
    expect(cancelled, isTrue);
    await body.close();
  });

  test('failed status does not consume unbounded error bodies', () async {
    final body = StreamController<List<int>>();
    final files = _client(
      _StreamClient((_) async => http.StreamedResponse(body.stream, 404)),
    );
    addTearDown(files.close);
    await expectLater(
      files.download('https://cdn.example/missing.png'),
      throwsA(isA<http.ClientException>()),
    );
    await body.close();
  });

  test('cannot start URL requests after its owning client closes', () async {
    var requests = 0;
    final files = _client(
      _StreamClient((_) async {
        requests++;
        return http.StreamedResponse(const Stream.empty(), 200);
      }),
    );
    files.close();
    await expectLater(
      files.download('https://cdn.example/image.png'),
      throwsStateError,
    );
    expect(requests, 0);
  });

  test('stream-to-disk follows pinned 3xx set and writes final body', () async {
    for (final status in [301, 302, 303, 307, 308]) {
      final requests = <Uri>[];
      final files = _client(
        _StreamClient((request) async {
          requests.add(request.url);
          expect(request.headers, isEmpty);
          expect(request.followRedirects, isFalse);
          if (requests.length == 1) {
            return http.StreamedResponse(
              const Stream.empty(),
              status,
              headers: {'location': '/final.bin'},
            );
          }
          return http.StreamedResponse(Stream.value([9, 8, 7]), 200);
        }),
      );
      final dir = await Directory.systemTemp.createTemp('seam3xx');
      final target = File('${dir.path}/out.bin');
      final name = await files.downloadToFile(
        'https://cdn.example/start.bin',
        target,
      );
      expect(name, 'start.bin', reason: 'status $status');
      expect(await target.readAsBytes(), [9, 8, 7], reason: 'status $status');
      expect(requests.length, 2, reason: 'status $status');
      files.close();
      await dir.delete(recursive: true);
    }
  });

  test('stream-to-disk never follows other 3xx or empty Location', () async {
    for (final status in [300, 304, 305, 306]) {
      var requests = 0;
      final files = _client(
        _StreamClient((_) async {
          requests++;
          return http.StreamedResponse(
            const Stream.empty(),
            status,
            headers: {'location': 'https://cdn.example/final.bin'},
          );
        }),
      );
      final dir = await Directory.systemTemp.createTemp('seam3xx');
      final target = File('${dir.path}/out.bin');
      await expectLater(
        files.downloadToFile('https://cdn.example/start.bin', target),
        throwsA(isA<http.ClientException>()),
      );
      expect(requests, 1, reason: 'status $status');
      expect(await target.exists(), isFalse, reason: 'status $status');
      files.close();
      await dir.delete(recursive: true);
    }
    var requests = 0;
    final files = _client(
      _StreamClient((_) async {
        requests++;
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': '  '},
        );
      }),
    );
    addTearDown(files.close);
    final dir = await Directory.systemTemp.createTemp('seam3xx');
    addTearDown(() => dir.delete(recursive: true));
    await expectLater(
      files.downloadToFile(
        'https://cdn.example/start.bin',
        File('${dir.path}/out.bin'),
      ),
      throwsFormatException,
    );
    expect(requests, 1);
  });

  test('stream-to-disk refuses downgrade and private hosts unsent', () async {
    for (final location in [
      'http://cdn.example/final.bin',
      'https://127.0.0.1/final.bin',
      'https://192.168.1.9/final.bin',
      'https://localhost/final.bin',
      'https://user:pass@cdn.example/final.bin',
    ]) {
      final requests = <Uri>[];
      final files = _client(
        _StreamClient((request) async {
          requests.add(request.url);
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': location},
          );
        }),
      );
      final dir = await Directory.systemTemp.createTemp('seam3xx');
      final target = File('${dir.path}/out.bin');
      await expectLater(
        files.downloadToFile('https://cdn.example/start.bin', target),
        throwsFormatException,
      );
      expect(requests.length, 1, reason: location);
      expect(await target.exists(), isFalse, reason: location);
      files.close();
      await dir.delete(recursive: true);
    }
  });

  test('stream-to-disk redirect budget: 3 follows ok, 4th refused', () async {
    var requests = 0;
    final files = _client(
      _StreamClient((_) async {
        requests++;
        if (requests <= 3) {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': '/hop$requests.bin'},
          );
        }
        return http.StreamedResponse(Stream.value([1]), 200);
      }),
    );
    addTearDown(files.close);
    final dir = await Directory.systemTemp.createTemp('seam3xx');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/out.bin');
    await files.downloadToFile('https://cdn.example/start.bin', target);
    expect(requests, 4);
    expect(await target.readAsBytes(), [1]);

    var loopRequests = 0;
    final loopFiles = _client(
      _StreamClient((_) async {
        loopRequests++;
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': '/loop$loopRequests.bin'},
        );
      }),
    );
    addTearDown(loopFiles.close);
    final loopTarget = File('${dir.path}/loop.bin');
    await expectLater(
      loopFiles.downloadToFile('https://cdn.example/start.bin', loopTarget),
      throwsFormatException,
    );
    expect(loopRequests, 4);
    expect(await loopTarget.exists(), isFalse);
  });

  test('private host literal forms refused as initial URL unsent', () async {
    for (final url in [
      'https://[::ffff:127.0.0.1]/final.bin',
      'https://[::]/final.bin',
      'https://localhost./final.bin',
      'https://foo.localhost./final.bin',
      'https://printer.local/final.bin',
      'https://2130706433/final.bin',
      'https://0x7f000001/final.bin',
      'https://10.0.0.9/final.bin',
      'https://172.16.0.9/final.bin',
      'https://169.254.169.254/final.bin',
      'https://[::1]/final.bin',
      'https://[fe80::1]/final.bin',
      'https://[fd00::1]/final.bin',
      'https://[64:ff9b::a9fe:a9fe]/final.bin',
      'https://[::7f00:1]/final.bin',
      'https://[2001::1]/final.bin',
      // Public https on a non-443 port is allowed (upstream behaviour,
      // integrate5 removed the 443-only fence); covered positively in
      // remote_files_client_test. Private hosts stay refused on any port:
      'https://10.0.0.9:2379/final.bin',
    ]) {
      var requests = 0;
      final files = _client(
        _StreamClient((_) async {
          requests++;
          return http.StreamedResponse(Stream.value([1]), 200);
        }),
      );
      final dir = await Directory.systemTemp.createTemp('seam3xx');
      final target = File('${dir.path}/out.bin');
      await expectLater(
        files.downloadToFile(url, target),
        throwsFormatException,
      );
      expect(requests, 0, reason: url);
      expect(await target.exists(), isFalse, reason: url);
      files.close();
      await dir.delete(recursive: true);
    }
  });

  test('stream-to-disk partial file deleted on mid-stream error', () async {
    final body = StreamController<List<int>>();
    final files = _client(
      _StreamClient(
        (_) async => http.StreamedResponse(body.stream, 200, contentLength: 10),
      ),
    );
    addTearDown(files.close);
    final dir = await Directory.systemTemp.createTemp('seam3xx');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/out.bin');
    final download = files.downloadToFile(
      'https://cdn.example/start.bin',
      target,
    );
    final assertion = expectLater(download, throwsA(anything));
    body.add([1, 2, 3]);
    await Future<void>.delayed(Duration.zero);
    body.addError(StateError('fixture stream failure'));
    await assertion;
    expect(await target.exists(), isFalse);
    await body.close();
  });

  test('stream-to-disk truncated body refused and partial deleted', () async {
    final files = _client(
      _StreamClient(
        (_) async =>
            http.StreamedResponse(Stream.value([1, 2]), 200, contentLength: 10),
      ),
    );
    addTearDown(files.close);
    final dir = await Directory.systemTemp.createTemp('seam3xx');
    addTearDown(() => dir.delete(recursive: true));
    final target = File('${dir.path}/out.bin');
    await expectLater(
      files.downloadToFile('https://cdn.example/start.bin', target),
      throwsFormatException,
    );
    expect(await target.exists(), isFalse);
  });
}
