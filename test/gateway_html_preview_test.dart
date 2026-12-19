import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/gateway_html_preview_controller.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/connection_mutation_barrier.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';


class _TrackingHttpClient extends http.BaseClient {
  _TrackingHttpClient(this._handler);

  final Future<http.StreamedResponse> Function(
    http.BaseRequest request,
    _TrackingHttpClient client,
  )
  _handler;

  bool closed = false;
  int closeCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _handler(request, this);

  @override
  void close() {
    closed = true;
    closeCount++;
  }
}

class _RecordedDownloadRequest {
  _RecordedDownloadRequest({
    required this.uri,
    required this.headers,
    required this.client,
  });

  final Uri uri;
  final Map<String, String> headers;
  final _TrackingHttpClient client;
}

class _PreviewTestGateway extends NextGenGateway {
  _PreviewTestGateway(
    super.connection, {
    required this.onFileRequest,
  }) : super(
         dashboard: DashboardClient.fromConnection(
           connection,
           httpClient: MockClient((_) async => http.Response('{}', 200)),
         ),
       );

  Future<http.StreamedResponse> Function(
    http.BaseRequest request,
    _TrackingHttpClient client,
  )
  onFileRequest;

  final List<_RecordedDownloadRequest> fileRequests = [];
  final List<_TrackingHttpClient> createdClients = [];

  @override
  void start() {}

  @override
  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
  }) async => {};

  @override
  Future<WsClient> connected({
    Duration timeout = const Duration(seconds: 20),
  }) async => throw StateError('not connected');

  @override
  RemoteFilesClient createFilesClient({
    String? sessionId,
    int? maxDownloadBytes,
  }) {
    late final _TrackingHttpClient httpClient;
    httpClient = _TrackingHttpClient((request, client) {
      fileRequests.add(
        _RecordedDownloadRequest(
          uri: request.url,
          headers: Map<String, String>.from(request.headers),
          client: client,
        ),
      );
      return onFileRequest(request, client);
    });
    createdClients.add(httpClient);
    return RemoteFilesClient.fromConnection(
      connection,
      sessionId: sessionId,
      maxDownloadBytes: maxDownloadBytes,
      httpClient: httpClient,
    );
  }
}

http.StreamedResponse _htmlResponse(
  String html, {
  int statusCode = 200,
  bool includeContentLength = true,
}) {
  final bytes = utf8.encode(html);
  return http.StreamedResponse(
    Stream<List<int>>.value(bytes),
    statusCode,
    contentLength: includeContentLength ? bytes.length : null,
    headers: const {'content-type': 'text/html; charset=utf-8'},
  );
}

SavedConnection _scopedConnection({
  String id = 'html-preview-conn',
  String profile = 'work',
}) => SavedConnection(
  id: id,
  label: 'Work Host',
  host: 'hermes.example',
  port: 8642,
  apiKey: '',
  useHttps: true,
  dashboardPortOverride: 9443,
  dashboardPrefix: '/prefix',
  dashboardProxied: true,
  gatewayProfile: profile,
  deploymentToken: 'deploy-tok',
  customHeaders: const {'X-Custom-Header': 'custom-val'},
  singleLogin: true,
  signInMethod: 'none',
);

Future<void> _settleAsync() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('GatewayHtmlPreviewTarget', () {
    test('parses supported POSIX, home, Windows, file URI and relative HTML paths', () {
      expect(
        GatewayHtmlPreviewTarget.tryParse('/absolute/template.html'),
        const GatewayHtmlPreviewTarget(
          path: '/absolute/template.html',
          isRelative: false,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('`/tmp/my%20report%25v2.HTML`'),
        const GatewayHtmlPreviewTarget(
          path: '/tmp/my%20report%25v2.HTML',
          isRelative: false,
          filename: 'my%20report%25v2.HTML',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('~/reports/summary.htm'),
        const GatewayHtmlPreviewTarget(
          path: '~/reports/summary.htm',
          isRelative: false,
          filename: 'summary.htm',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse(r'C:\Users\me\template.html'),
        const GatewayHtmlPreviewTarget(
          path: r'C:\Users\me\template.html',
          isRelative: false,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('D:/work/view.xhtml'),
        const GatewayHtmlPreviewTarget(
          path: 'D:/work/view.xhtml',
          isRelative: false,
          filename: 'view.xhtml',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('file:///Users/me/my%20template.html'),
        const GatewayHtmlPreviewTarget(
          path: '/Users/me/my template.html',
          isRelative: false,
          filename: 'my template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('file://localhost/tmp/template.html'),
        const GatewayHtmlPreviewTarget(
          path: '/tmp/template.html',
          isRelative: false,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('file:///C:/Users/me/template.html'),
        const GatewayHtmlPreviewTarget(
          path: r'C:\Users\me\template.html',
          isRelative: false,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('./template.html'),
        const GatewayHtmlPreviewTarget(
          path: './template.html',
          isRelative: true,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('../out/template.html'),
        const GatewayHtmlPreviewTarget(
          path: '../out/template.html',
          isRelative: true,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('out/template.html'),
        const GatewayHtmlPreviewTarget(
          path: 'out/template.html',
          isRelative: true,
          filename: 'template.html',
        ),
      );
      expect(
        GatewayHtmlPreviewTarget.tryParse('template.html'),
        const GatewayHtmlPreviewTarget(
          path: 'template.html',
          isRelative: true,
          filename: 'template.html',
        ),
      );
    });

    test('never reinterprets web URLs, unsafe/custom schemes or non-HTML paths', () {
      const rejected = [
        '',
        '   ',
        'https://example.com/template.html',
        'http://localhost:3000/template.html',
        'example.com/template.html',
        'sub.domain.org/docs/index.html',
        'localhost:8080/index.html',
        '127.0.0.1:5173/index.html',
        '//example.com/template.html',
        'javascript:alert(1)//template.html',
        'data:text/html,<h1>hi</h1>',
        'data:text/html,/tmp/template.html',
        'intent://scan/template.html',
        'hermes://open/template.html',
        'blob:https://example.com/template.html',
        'custom:template.html',
        'sandbox:/tmp/template.html',
        'file://evil.example/tmp/template.html',
        'file:///tmp/template.html?token=1',
        'file:///tmp/template.html#frag',
        'file:///etc/passwd',
        '/etc/hosts',
        '~/notes.md',
        r'C:\Users\me\secret.txt',
        '/tmp/.html',
        '/tmp/bad\nname.html',
      ];
      for (final raw in rejected) {
        expect(
          GatewayHtmlPreviewTarget.tryParse(raw),
          isNull,
          reason: 'should reject $raw',
        );
      }
    });
  });

  group('GatewayHtmlPreviewController direct (dormant, no chat wiring)', () {
    test('close while held cancels client and discards late response', () async {
      final hold = Completer<http.StreamedResponse>();
      final gateway = _PreviewTestGateway(
        _scopedConnection(id: 'race-close'),
        onFileRequest: (_, _) => hold.future,
      );
      addTearDown(gateway.dispose);
      final controller = GatewayHtmlPreviewController(
        createFilesClient: ({required sessionId, required maxDownloadBytes}) =>
            gateway.createFilesClient(
              sessionId: sessionId,
              maxDownloadBytes: maxDownloadBytes,
            ),
        captureScope: () => const GatewayHtmlPreviewScope(
          connectionId: 'race-close',
          accountEpoch: null,
          profile: 'work',
          storedSessionId: 's-1',
          runtimeId: 'rt-1',
          bindingEpoch: 0,
        ),
        isScopeCurrent: (_) => true,
      );
      addTearDown(controller.dispose);
      final target = GatewayHtmlPreviewTarget.tryParse('/tmp/held.html')!;
      final opening = controller.open(target);
      await _settleAsync();
      expect(controller.isOpen, isTrue);
      expect(controller.loading, isTrue);
      controller.close(target: '/tmp/other.html');
      expect(controller.isOpen, isTrue);
      controller.close(target: 'file:///tmp/held.html');
      expect(controller.isOpen, isFalse);
      expect(gateway.createdClients.single.closed, isTrue);
      hold.complete(_htmlResponse('<h1>Stale</h1>'));
      await opening;
      await _settleAsync();
      expect(controller.isOpen, isFalse);
      expect(controller.htmlText, isNull);
    });
  });
}
