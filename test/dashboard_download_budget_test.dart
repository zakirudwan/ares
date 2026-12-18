import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:http/http.dart' as http;

class _StreamingClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) handler;
  _StreamingClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

void main() {
  test('bounded download rejects Content-Length before buffering', () async {
    var cancelled = false;
    final controller = StreamController<List<int>>(
      onCancel: () => cancelled = true,
    );
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (request) async =>
            http.StreamedResponse(controller.stream, 200, contentLength: 6),
      ),
    );
    await expectLater(
      dashboard.apiGetBytes('fs/download', maxBytes: 4),
      throwsA(isA<DownloadSizeLimitException>()),
    );
    expect(cancelled, isTrue);
    await controller.close();
    dashboard.close();
  });

  test('bounded chunked download cancels at the actual byte budget', () async {
    var cancelled = false;
    var emitted = 0;
    Stream<List<int>> body() async* {
      try {
        for (var i = 0; i < 100; i++) {
          emitted++;
          yield [1, 2];
        }
      } finally {
        cancelled = true;
      }
    }

    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (request) async => http.StreamedResponse(body(), 200),
      ),
    );
    await expectLater(
      dashboard.apiGetBytes('fs/download', maxBytes: 4),
      throwsA(isA<DownloadSizeLimitException>()),
    );
    expect(cancelled, isTrue);
    expect(emitted, 3);
    dashboard.close();
  });

  test(
    'exact-budget file preserves bytes, filename and source scope',
    () async {
      late Uri requested;
      final files = RemoteFilesClient.fromConnection(
        SavedConnection(
          id: 'fixture',
          label: 'Fixture',
          host: 'fixture.test',
          port: 8642,
          apiKey: 'not-a-real-key',
          dashboardProxied: true,
          useHttps: true,
          dashboardPrefix: '/prefix',
          dashboardPortOverride: 443,
          gatewayProfile: 'work',
        ),
        sessionId: 'stored-a',
        maxDownloadBytes: 4,
        httpClient: _StreamingClient((request) async {
          requested = request.url;
          return http.StreamedResponse(
            Stream.fromIterable([
              [1, 2],
              [3, 4],
            ]),
            200,
            headers: {
              'content-disposition': 'attachment; filename="report.pdf"',
            },
          );
        }),
      );
      final result = await files.download('/server/report.pdf');
      expect(result.bytes, [1, 2, 3, 4]);
      expect(result.filename, 'report.pdf');
      expect(requested.scheme, 'https');
      expect(requested.host, 'fixture.test');
      expect(requested.port, 443);
      expect(requested.path, '/prefix/api/fs/download');
      expect(requested.queryParameters, {
        'path': '/server/report.pdf',
        'profile': 'work',
        'session_id': 'stored-a',
      });
      files.close();
    },
  );

  test(
    'bounded auth retry retains the size limit and reauthenticates once',
    () async {
      var logins = 0;
      var gets = 0;
      final dashboard = DashboardClient(
        host: 'fixture.test',
        username: 'fixture',
        password: 'fixture-only',
        httpClient: _StreamingClient((request) async {
          if (request.url.path == '/auth/password-login') {
            logins++;
            return http.StreamedResponse(
              Stream.value(utf8.encode('{}')),
              200,
              headers: {
                'set-cookie': 'hermes_session_at=fixture-$logins; HttpOnly',
              },
            );
          }
          expect(
            request.headers['Cookie'],
            'hermes_session_at=fixture-$logins',
          );
          gets++;
          return gets == 1
              ? http.StreamedResponse(const Stream.empty(), 401)
              : http.StreamedResponse(
                  Stream.value([1, 2, 3, 4, 5]),
                  200,
                  contentLength: 5,
                );
        }),
      );
      await expectLater(
        dashboard.apiGetBytes('fs/download', maxBytes: 4),
        throwsA(isA<DownloadSizeLimitException>()),
      );
      expect(logins, 2);
      expect(gets, 2);
      dashboard.close();
    },
  );

  test('invalid budget makes no network call', () async {
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (_) async => throw StateError('must not call'),
      ),
    );
    await expectLater(
      dashboard.apiGetBytes('fs/download', maxBytes: 0),
      throwsArgumentError,
    );
    dashboard.close();
  });

  test(
    'redirects are never followed with credentials on download paths',
    () async {
      for (final capped in [true, false]) {
        final requests = <http.BaseRequest>[];
        final dashboard = DashboardClient(
          host: 'fixture.test',
          proxied: true,
          httpClient: _StreamingClient((request) async {
            requests.add(request);
            return http.StreamedResponse(
              const Stream.empty(),
              302,
              headers: {'location': 'https://evil.example/steal'},
            );
          }),
        );
        await expectLater(
          dashboard.apiGetBytes('fs/download', maxBytes: capped ? 1024 : null),
          throwsA(
            isA<DashboardHttpException>().having(
              (e) => e.statusCode,
              'statusCode',
              302,
            ),
          ),
        );
        expect(requests, hasLength(1), reason: 'redirect target never hit');
        expect(requests.single.followRedirects, isFalse);
        dashboard.close();
      }
      // File download path: same refusal, no partial file.
      final requests = <http.BaseRequest>[];
      final dashboard = DashboardClient(
        host: 'fixture.test',
        proxied: true,
        httpClient: _StreamingClient((request) async {
          requests.add(request);
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': 'https://evil.example/steal'},
          );
        }),
      );
      final target = File(
        '${Directory.systemTemp.path}/hermes-redirect-test-$pid.bin',
      );
      await expectLater(
        dashboard.apiDownloadToFile('fs/download', target, maxBytes: 1024),
        throwsA(isA<DashboardHttpException>()),
      );
      expect(requests.single.followRedirects, isFalse);
      expect(await target.exists(), isFalse);
      dashboard.close();
    },
  );

  test(
    'file download: progress exact, cancel aborts and cleans partial',
    () async {
      final temp = await Directory.systemTemp.createTemp('dl-cancel-');
      addTearDown(() => temp.delete(recursive: true));
      var sourceCancelled = false;
      Stream<List<int>> body() async* {
        try {
          for (var i = 0; i < 100; i++) {
            yield List<int>.filled(1024, 1);
            await Future<void>.delayed(Duration.zero);
          }
        } finally {
          sourceCancelled = true;
        }
      }

      final dashboard = DashboardClient(
        host: 'fixture.test',
        proxied: true,
        httpClient: _StreamingClient(
          (request) async =>
              http.StreamedResponse(body(), 200, contentLength: 100 * 1024),
        ),
      );
      final target = File('${temp.path}/out.bin');
      final progress = <int>[];
      var cancelled = false;
      await expectLater(
        dashboard.apiDownloadToFile(
          'fs/download',
          target,
          maxBytes: 1024 * 1024,
          isCancelled: () => cancelled,
          onProgress: (received, total) {
            progress.add(received);
            expect(total, 100 * 1024);
            if (received >= 3072) cancelled = true;
          },
        ),
        throwsA(isA<StateError>()),
      );
      expect(progress.first, 1024);
      expect(sourceCancelled, isTrue);
      expect(await target.exists(), isFalse, reason: 'partial cleaned');
      dashboard.close();
    },
  );

  test('upload redirect is never followed with credentials', () async {
    final temp = await Directory.systemTemp.createTemp('upload-redirect-');
    addTearDown(() => temp.delete(recursive: true));
    final source = File('${temp.path}/report.pdf')
      ..writeAsStringSync('PDF body');
    final requests = <http.BaseRequest>[];
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient((request) async {
        requests.add(request);
        // Drain the streamed multipart body like a real client.
        unawaited(request.finalize().drain<void>());
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://evil.example/steal'},
        );
      }),
    );
    final res = await dashboard.apiUploadStream(
      source,
      targetPath: '/home/me/report.pdf',
      filename: 'report.pdf',
    );
    expect(res.statusCode, 302, reason: 'redirect surfaced, not followed');
    expect(requests, hasLength(1), reason: 'redirect target never hit');
    expect(requests.single.followRedirects, isFalse);
    dashboard.close();
  });

  test('empty body + cancelled is never a successful download', () async {
    final temp = await Directory.systemTemp.createTemp('dl-empty-cancel-');
    addTearDown(() => temp.delete(recursive: true));
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (request) async =>
            http.StreamedResponse(const Stream.empty(), 200, contentLength: 0),
      ),
    );
    final target = File('${temp.path}/out.bin');
    await expectLater(
      dashboard.apiDownloadToFile(
        'fs/download',
        target,
        maxBytes: 1024,
        isCancelled: () => true,
      ),
      throwsA(isA<StateError>()),
    );
    expect(await target.exists(), isFalse, reason: 'no partial/success file');
    dashboard.close();
  });

  test('cancel landing with the last chunk cleans the partial', () async {
    final temp = await Directory.systemTemp.createTemp('dl-last-cancel-');
    addTearDown(() => temp.delete(recursive: true));
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (request) async => http.StreamedResponse(
          Stream.fromIterable([
            [1, 2, 3],
          ]),
          200,
          contentLength: 3,
        ),
      ),
    );
    final target = File('${temp.path}/out.bin');
    var cancelled = false;
    await expectLater(
      dashboard.apiDownloadToFile(
        'fs/download',
        target,
        maxBytes: 1024,
        isCancelled: () => cancelled,
        onProgress: (received, _) {
          if (received == 3) cancelled = true;
        },
      ),
      throwsA(isA<StateError>()),
    );
    expect(await target.exists(), isFalse, reason: 'partial cleaned');
    dashboard.close();
  });

  test('file download cap aborts mid-stream and cleans partial', () async {
    final temp = await Directory.systemTemp.createTemp('dl-cap-');
    addTearDown(() => temp.delete(recursive: true));
    final dashboard = DashboardClient(
      host: 'fixture.test',
      proxied: true,
      httpClient: _StreamingClient(
        (request) async => http.StreamedResponse(
          Stream.fromIterable([
            List<int>.filled(600, 1),
            List<int>.filled(600, 2),
            List<int>.filled(600, 3),
          ]),
          200,
        ),
      ),
    );
    final target = File('${temp.path}/out.bin');
    await expectLater(
      dashboard.apiDownloadToFile('fs/download', target, maxBytes: 1000),
      throwsA(isA<DownloadSizeLimitException>()),
    );
    expect(await target.exists(), isFalse);
    dashboard.close();
  });
}
