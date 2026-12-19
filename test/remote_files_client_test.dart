import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';

void main() {
  DashboardClient dashboardWith(
    Future<http.Response> Function(http.Request request) handler,
  ) => DashboardClient(
    host: 'hermes.local',
    port: 9119,
    proxied: true,
    httpClient: MockClient(handler),
  );

  test('loads the default working directory', () async {
    final dashboard = dashboardWith((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/fs/default-cwd');
      return http.Response(
        jsonEncode({'cwd': '/srv/project', 'branch': 'main'}),
        200,
      );
    });
    final client = RemoteFilesClient(dashboard: dashboard);

    final root = await client.defaultDirectory();

    expect(root.path, '/srv/project');
    expect(root.branch, 'main');
    client.close();
  });

  test('lists directories before files and preserves server paths', () async {
    final dashboard = dashboardWith((request) async {
      expect(request.url.path, '/api/fs/list');
      expect(request.url.queryParameters['path'], '/srv/project');
      return http.Response(
        jsonEncode({
          'entries': [
            {
              'name': 'README.md',
              'path': '/srv/project/README.md',
              'isDirectory': false,
            },
            {'name': 'lib', 'path': '/srv/project/lib', 'isDirectory': true},
          ],
        }),
        200,
      );
    });
    final client = RemoteFilesClient(dashboard: dashboard);

    final entries = await client.listDirectory('/srv/project');

    expect(entries.map((entry) => entry.name), ['lib', 'README.md']);
    expect(entries.first.isDirectory, isTrue);
    client.close();
  });

  test('reads a text preview with language and truncation metadata', () async {
    final dashboard = dashboardWith((request) async {
      expect(request.url.path, '/api/fs/read-text');
      expect(request.url.queryParameters['path'], '/srv/project/main.dart');
      return http.Response(
        jsonEncode({
          'path': '/srv/project/main.dart',
          'text': 'void main() {}',
          'language': 'dart',
          'mimeType': 'text/x-dart',
          'byteSize': 14,
          'binary': false,
          'truncated': true,
        }),
        200,
      );
    });
    final client = RemoteFilesClient(dashboard: dashboard);

    final preview = await client.readText('/srv/project/main.dart');

    expect(preview.text, 'void main() {}');
    expect(preview.language, 'dart');
    expect(preview.truncated, isTrue);
    client.close();
  });

  test('downloads bytes with the server filename', () async {
    final dashboard = dashboardWith((request) async {
      expect(request.url.path, '/api/fs/download');
      expect(request.url.queryParameters['path'], '/srv/project/report.pdf');
      return http.Response.bytes(
        [1, 2, 3],
        200,
        headers: {'content-disposition': 'attachment; filename="report.pdf"'},
      );
    });
    final client = RemoteFilesClient(dashboard: dashboard);

    final download = await client.download('/srv/project/report.pdf');

    expect(download.filename, 'report.pdf');
    expect(download.bytes, [1, 2, 3]);
    client.close();
  });

  test(
    'connection factory preserves proxy, profile, and stored session scope',
    () async {
      final requests = <http.Request>[];
      final client = RemoteFilesClient.fromConnection(
        SavedConnection(
          id: 'scoped',
          label: 'Scoped',
          host: 'hermes.example',
          port: 8642,
          apiKey: '',
          useHttps: true,
          dashboardPortOverride: 9443,
          dashboardPrefix: '/dashboard',
          dashboardProxied: true,
          gatewayProfile: 'work',
        ),
        sessionId: 'stored-session-42',
        httpClient: MockClient((request) async {
          requests.add(request);
          switch (request.url.path) {
            case '/dashboard/api/fs/default-cwd':
              return http.Response(jsonEncode({'cwd': '/srv/work'}), 200);
            case '/dashboard/api/fs/list':
              return http.Response(jsonEncode({'entries': <Object>[]}), 200);
            case '/dashboard/api/fs/read-text':
              return http.Response(
                jsonEncode({'path': '/srv/work/readme', 'text': 'ok'}),
                200,
              );
            case '/dashboard/api/fs/download':
              return http.Response.bytes([7], 200);
            default:
              return http.Response('unexpected ${request.url}', 500);
          }
        }),
      );

      await client.defaultDirectory();
      await client.listDirectory('/srv/work');
      await client.readText('/srv/work/readme');
      await client.download('/srv/work/artifact');

      expect(requests, hasLength(4));
      expect(requests.every((request) => request.url.port == 9443), isTrue);
      expect(
        requests.every(
          (request) => request.url.queryParameters['profile'] == 'work',
        ),
        isTrue,
      );
      expect(
        requests
            .take(3)
            .every(
              (request) =>
                  !request.url.queryParameters.containsKey('session_id'),
            ),
        isTrue,
      );
      expect(requests.last.url.queryParameters, {
        'path': '/srv/work/artifact',
        'profile': 'work',
        'session_id': 'stored-session-42',
      });
      expect(
        requests.every(
          (request) => !request.headers.containsKey('x-hermes-session-token'),
        ),
        isTrue,
      );
      client.close();
    },
  );

  test(
    'download without explicit budget is capped at preview budget',
    () async {
      final dashboard = dashboardWith((request) async {
        return http.Response.bytes(
          Uint8List(maxAttachmentDownloadBytes + 1),
          200,
        );
      });
      final client = RemoteFilesClient(dashboard: dashboard);
      await expectLater(
        client.download('/srv/project/huge.bin'),
        throwsA(isA<DownloadSizeLimitException>()),
      );
      client.close();
    },
  );

  test('explicit larger budget opts in beyond the preview cap', () async {
    final dashboard = dashboardWith((request) async {
      return http.Response.bytes(
        Uint8List(maxAttachmentDownloadBytes + 1),
        200,
      );
    });
    final client = RemoteFilesClient(
      dashboard: dashboard,
      maxDownloadBytes: maxAttachmentDownloadBytes + 10,
    );
    final download = await client.download('/srv/project/huge.bin');
    expect(download.bytes.length, maxAttachmentDownloadBytes + 1);
    client.close();
  });

  test('downloadToFile plumbs maxBytes cap and isCancelled', () async {
    final temp = await Directory.systemTemp.createTemp('remote-plumb-');
    addTearDown(() => temp.delete(recursive: true));
    final dashboard = dashboardWith((request) async {
      expect(request.followRedirects, isFalse);
      return http.Response.bytes([1, 2, 3, 4, 5], 200);
    });
    final client = RemoteFilesClient(dashboard: dashboard);
    final target = File('${temp.path}/out.bin');
    // Cap below body size: refused, no partial file.
    await expectLater(
      client.downloadToFile('/srv/big.bin', target, maxBytes: 4),
      throwsA(isA<DownloadSizeLimitException>()),
    );
    expect(await target.exists(), isFalse);
    // Cancel probe honored.
    await expectLater(
      client.downloadToFile(
        '/srv/big.bin',
        target,
        maxBytes: 1024,
        isCancelled: () => true,
      ),
      throwsA(isA<StateError>()),
    );
    expect(await target.exists(), isFalse);
    // Within cap: exact bytes and server filename fallback.
    final name = await client.downloadToFile(
      '/srv/big.bin',
      target,
      maxBytes: 1024,
    );
    expect(name, 'big.bin');
    expect(await target.readAsBytes(), [1, 2, 3, 4, 5]);
    client.close();
  });

  test('public https URL on a non-443 port downloads (upstream port)',
      () async {
    final seen = <Uri>[];
    final client = RemoteFilesClient(
      dashboard: dashboardWith((_) async => http.Response('unused', 500)),
      urlHttpClient: MockClient((request) async {
        seen.add(request.url);
        return http.Response.bytes([9, 8, 7], 200);
      }),
    );
    final download =
        await client.download('https://images.example.com:8443/pic.png');
    expect(download.bytes, [9, 8, 7]);
    expect(seen.single.port, 8443);
    client.close();
  });

  test('public URL fence still refuses private, http and credential URLs',
      () async {
    var hits = 0;
    final client = RemoteFilesClient(
      dashboard: dashboardWith((_) async => http.Response('unused', 500)),
      urlHttpClient: MockClient((request) async {
        hits++;
        return http.Response.bytes([1], 200);
      }),
    );
    for (final bad in [
      'https://192.168.1.10:8443/pic.png',
      'http://images.example.com/pic.png',
      'https://user:pass@images.example.com/pic.png',
    ]) {
      await expectLater(
        client.download(bad),
        throwsA(isA<FormatException>()),
        reason: bad,
      );
    }
    expect(hits, 0);
    client.close();
  });
}
