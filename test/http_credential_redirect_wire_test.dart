// Wire gate: credentialed clients must never follow a redirect hop.
//
// Two loopback origins on different ports. Origin A answers every request
// with a redirect to origin B (or a same-origin relative target); B would
// answer 200, so a client that followed the hop would change its outcome
// and leak its credential header to B. Every test asserts B saw zero hits,
// A received the credential, and the caller outcome is the fail-closed /
// degraded one for the 3xx status itself.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/ai_search_query_rewriter.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart';
import 'package:hermes_android/core/services/local_runtime_platform.dart';
import 'package:http/http.dart' as http;

class _Origin {
  _Origin(this.server);

  final HttpServer server;
  int hits = 0;
  final List<String> paths = [];
  final List<Map<String, String?>> headers = [];

  String get base => 'http://127.0.0.1:${server.port}';

  String? header(String name) => headers.isEmpty ? null : headers.first[name];
}

Future<_Origin> _bind(
  Future<void> Function(HttpRequest request, _Origin self) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  late final _Origin origin;
  origin = _Origin(server);
  server.listen((request) async {
    origin.hits++;
    origin.paths.add(request.uri.path);
    origin.headers.add({
      'authorization': request.headers.value('authorization'),
      'xi-api-key': request.headers.value('xi-api-key'),
      'x-hermes-session-token': request.headers.value('x-hermes-session-token'),
    });
    // Drain the request body so the client never stalls on a full buffer.
    await request.drain<void>();
    await handle(request, origin);
  });
  return origin;
}

Future<void> _redirect(HttpRequest request, int status, String location) {
  request.response
    ..statusCode = status
    ..headers.set(HttpHeaders.locationHeader, location)
    ..write('redirecting');
  return request.response.close();
}

Future<void> _ok(HttpRequest request) {
  request.response
    ..statusCode = HttpStatus.ok
    ..headers.contentType = ContentType.json
    ..write(
      '{"query":"leaked rewrite","status":"ok",'
      '"runtime_ready":true,"model_ready":true}',
    );
  return request.response.close();
}

/// A redirects (cross-origin, to B) with [status]; B answers 200.
Future<({_Origin a, _Origin b})> _pair(int status) async {
  final b = await _bind((request, _) => _ok(request));
  final a = await _bind(
    (request, _) => _redirect(request, status, '${b.base}/target'),
  );
  return (a: a, b: b);
}

/// Records the followRedirects flag the production code hands to its
/// inner client. dart:io does not follow POST redirects with a body the
/// same way it follows GET, so the wire tests alone cannot prove the
/// wrapper is load-bearing for the POST clients; this flag can.
class _RecordingClient extends http.BaseClient {
  bool? followRedirects;
  int status = 307;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    followRedirects = request.followRedirects;
    // Drain the body like a real transport would.
    await request.finalize().drain<void>();
    return http.StreamedResponse(
      Stream.value('redirecting'.codeUnits),
      status,
      headers: {'location': 'http://127.0.0.1:9/target'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test installs a mock HttpClient that answers 400 to everything;
  // this file needs real loopback sockets.
  HttpOverrides.global = null;

  final servers = <HttpServer>[];
  tearDown(() async {
    for (final server in servers) {
      await server.close(force: true);
    }
    servers.clear();
  });

  Future<({_Origin a, _Origin b})> pair(int status) async {
    final result = await _pair(status);
    servers.addAll([result.a.server, result.b.server]);
    return result;
  }

  for (final status in [302, 307]) {
    test('wire: local health probe $status cross-origin is not followed, '
        'session token stays on A', () async {
      final (:a, :b) = await pair(status);
      final ready = await defaultLocalHealthProbe(
        a.server.port,
        'fixture-session-token',
      );
      expect(ready, isFalse);
      expect(a.hits, 1);
      expect(a.paths, ['/api/local-runtime/ready']);
      expect(a.header('x-hermes-session-token'), 'fixture-session-token');
      expect(b.hits, 0);
    });
  }

  VoiceClientConfigStore store({http.Client? httpClient}) {
    final created = VoiceClientConfigStore(
      fetchConfig: () async => null,
      httpClient: httpClient,
    );
    addTearDown(created.dispose);
    return created;
  }

  DirectTtsConfig tts(String base, {String wire = 'elevenlabs-tts'}) =>
      DirectTtsConfig(
        wire: wire,
        provider: 'fixture-provider',
        baseUrl: base,
        apiKey: 'fixture-voice-key',
        model: 'fixture-model',
        voice: 'fixture-voice',
        speed: null,
        extraBody: const {},
      );

  DirectSttConfig stt(String base) => DirectSttConfig(
    wire: 'elevenlabs-stt',
    provider: 'fixture-provider',
    baseUrl: base,
    apiKey: 'fixture-voice-key',
    model: 'fixture-model',
    language: null,
    timeoutSeconds: 5,
    hallucinationPhrases: const [],
    repeatPattern: null,
  );

  test('wire: voice TTS xi-api-key 307 cross-origin fails closed with status, '
      'key never reaches B (injected client is wrapped)', () async {
    final (:a, :b) = await pair(307);
    final voice = store(httpClient: http.Client());
    await expectLater(
      voice.synthesize(
        'hello',
        config: VoiceClientConfig(stt: null, tts: tts(a.base)),
      ),
      throwsA(
        isA<ClientDirectVoiceException>()
            .having((e) => e.message, 'message', contains('307'))
            .having(
              (e) => e.message,
              'message',
              isNot(contains('fixture-voice-key')),
            )
            .having((e) => e.message, 'message', isNot(contains(b.base))),
      ),
    );
    expect(a.hits, 1);
    expect(a.header('xi-api-key'), 'fixture-voice-key');
    expect(b.hits, 0);
  });

  for (final status in [302, 307]) {
    test('wire: voice STT xi-api-key $status cross-origin fails closed, '
        'key never reaches B', () async {
      final (:a, :b) = await pair(status);
      final dir = await Directory.systemTemp.createTemp('voice-wire-');
      addTearDown(() => dir.delete(recursive: true));
      final audio = File('${dir.path}/clip.mp3')
        ..writeAsBytesSync([0x49, 0x44, 0x33]);
      final voice = store(httpClient: http.Client());
      await expectLater(
        voice.transcribe(
          audio.path,
          fileName: 'clip.mp3',
          mimeType: 'audio/mpeg',
          config: VoiceClientConfig(stt: stt(a.base), tts: null),
        ),
        throwsA(
          isA<ClientDirectVoiceException>()
              .having((e) => e.message, 'message', contains('$status'))
              .having(
                (e) => e.message,
                'message',
                isNot(contains('fixture-voice-key')),
              )
              .having((e) => e.message, 'message', isNot(contains(b.base))),
        ),
      );
      expect(a.hits, 1);
      expect(a.header('xi-api-key'), 'fixture-voice-key');
      expect(b.hits, 0);
    });
  }

  test('wire: voice TTS Bearer 302 cross-origin fails closed, '
      'Authorization never reaches B', () async {
    final (:a, :b) = await pair(302);
    final voice = store();
    await expectLater(
      voice.synthesize(
        'hello',
        config: VoiceClientConfig(
          stt: null,
          tts: tts(a.base, wire: 'openai-speech'),
        ),
      ),
      throwsA(
        isA<ClientDirectVoiceException>().having(
          (e) => e.message,
          'message',
          contains('302'),
        ),
      ),
    );
    expect(a.hits, 1);
    expect(a.header('authorization'), 'Bearer fixture-voice-key');
    expect(b.hits, 0);
  });

  for (final status in [302, 307]) {
    test('wire: ai search rewriter $status cross-origin degrades to original, '
        'Bearer never reaches B (injected client is wrapped)', () async {
      final (:a, :b) = await pair(status);
      final rewriter = AiSearchQueryRewriter(
        baseUrl: a.base,
        apiKey: 'fixture-search-key',
        httpClient: http.Client(),
      );
      addTearDown(rewriter.close);
      final rewritten = await rewriter.rewrite(
        query: 'original question',
        provider: 'fixture',
        model: 'fixture-model',
      );
      expect(rewritten, 'original question');
      expect(a.hits, 1);
      expect(a.header('authorization'), 'Bearer fixture-search-key');
      expect(b.hits, 0);
    });
  }

  test('wire: ai search rewriter default client 302 cross-origin degrades '
      'to original, Bearer never reaches B', () async {
    final (:a, :b) = await pair(302);
    final rewriter = AiSearchQueryRewriter(
      baseUrl: a.base,
      apiKey: 'fixture-search-key',
    );
    addTearDown(rewriter.close);
    final rewritten = await rewriter.rewrite(
      query: 'original question',
      provider: 'fixture',
      model: 'fixture-model',
    );
    expect(rewritten, 'original question');
    expect(a.hits, 1);
    expect(a.header('authorization'), 'Bearer fixture-search-key');
    expect(b.hits, 0);
  });

  test(
    'voice wrapper forces followRedirects=false on the inner client',
    () async {
      final recording = _RecordingClient();
      final voice = store(httpClient: recording);
      await expectLater(
        voice.synthesize(
          'hello',
          config: VoiceClientConfig(stt: null, tts: tts('http://127.0.0.1:9')),
        ),
        throwsA(isA<ClientDirectVoiceException>()),
      );
      expect(recording.followRedirects, isFalse);
    },
  );

  test(
    'rewriter wrapper forces followRedirects=false on the inner client',
    () async {
      final recording = _RecordingClient()..status = 302;
      final rewriter = AiSearchQueryRewriter(
        baseUrl: 'http://127.0.0.1:9',
        apiKey: 'fixture-search-key',
        httpClient: recording,
      );
      addTearDown(rewriter.close);
      final rewritten = await rewriter.rewrite(
        query: 'original question',
        provider: 'fixture',
        model: 'fixture-model',
      );
      expect(rewritten, 'original question');
      expect(recording.followRedirects, isFalse);
    },
  );

  test(
    'wire: ai search rewriter same-origin relative 302 is not followed',
    () async {
      final a = await _bind((request, _) async {
        if (request.uri.path == '/v1/search/rewrite') {
          await _redirect(request, 302, '/v1/search/rewrite-target');
        } else {
          await _ok(request);
        }
      });
      servers.add(a.server);
      final rewriter = AiSearchQueryRewriter(
        baseUrl: a.base,
        apiKey: 'fixture-search-key',
        httpClient: http.Client(),
      );
      addTearDown(rewriter.close);
      final rewritten = await rewriter.rewrite(
        query: 'original question',
        provider: 'fixture',
        model: 'fixture-model',
      );
      expect(rewritten, 'original question');
      expect(a.hits, 1);
      expect(a.paths, ['/v1/search/rewrite']);
      expect(a.header('authorization'), 'Bearer fixture-search-key');
    },
  );
}
