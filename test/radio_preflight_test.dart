// Direct tests for resolveRadioStream preflight (previously zero direct
// coverage; only widget tests exercised it through a fake metadata client).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/presentation/radio.dart';
import 'package:http/http.dart' as http;

class _Scripted extends http.BaseClient {
  _Scripted(this.handler);
  final http.StreamedResponse Function(http.BaseRequest request) handler;
  final requests = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    return handler(request);
  }
}

http.StreamedResponse _resp(
  int status, {
  Map<String, String> headers = const {},
  Stream<List<int>>? body,
}) => http.StreamedResponse(
  body ?? const Stream.empty(),
  status,
  headers: headers,
);

void main() {
  group('resolveRadioStream', () {
    test('accepts a public https audio stream (any port)', () async {
      final client = _Scripted(
        (_) => _resp(200, headers: {'content-type': 'audio/mpeg'}),
      );
      final uri = await resolveRadioStream(
        Uri.parse('https://stream.example.com:8010/erweb.mp3'),
        client: client,
      );
      expect(uri.host, 'stream.example.com');
      expect(client.requests, hasLength(1));
    });

    test(
      'F1: initial private/http/fragment URL refused before any fetch',
      () async {
        for (final bad in [
          'https://192.168.1.10/stream.mp3',
          'https://localhost/stream.mp3',
          'http://stream.example.com/stream.mp3',
          'https://stream.example.com/stream.mp3#frag',
          'https://user:pass@stream.example.com/stream.mp3',
        ]) {
          final client = _Scripted((_) => _resp(200));
          await expectLater(
            resolveRadioStream(Uri.parse(bad), client: client),
            throwsA(isA<SocketException>()),
            reason: bad,
          );
          expect(client.requests, isEmpty, reason: bad);
        }
      },
    );

    test('redirect to a private host is refused', () async {
      final client = _Scripted(
        (_) => _resp(302, headers: {'location': 'https://10.0.0.5/x.mp3'}),
      );
      await expectLater(
        resolveRadioStream(
          Uri.parse('https://stream.example.com/x.mp3'),
          client: client,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(client.requests, hasLength(1));
    });

    test('follows a public redirect chain to the final audio URL', () async {
      var hop = 0;
      final client = _Scripted((_) {
        hop++;
        return hop == 1
            ? _resp(
                301,
                headers: {'location': 'https://cdn.example.com/final.mp3'},
              )
            : _resp(200, headers: {'content-type': 'application/ogg'});
      });
      final uri = await resolveRadioStream(
        Uri.parse('https://stream.example.com/x.mp3'),
        client: client,
      );
      expect(uri.toString(), 'https://cdn.example.com/final.mp3');
    });

    test('F2: content-type case and parameters are accepted', () async {
      final client = _Scripted(
        (_) => _resp(200, headers: {'content-type': 'Audio/MPEG; x=1'}),
      );
      final uri = await resolveRadioStream(
        Uri.parse('https://stream.example.com/x.mp3'),
        client: client,
      );
      expect(uri.host, 'stream.example.com');
    });

    test('non-audio content type and bad status are refused', () async {
      final html = _Scripted(
        (_) => _resp(200, headers: {'content-type': 'text/html'}),
      );
      await expectLater(
        resolveRadioStream(Uri.parse('https://s.example.com/x'), client: html),
        throwsA(isA<SocketException>()),
      );
      final missing = _Scripted((_) => _resp(404));
      await expectLater(
        resolveRadioStream(
          Uri.parse('https://s.example.com/x'),
          client: missing,
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('redirect loop beyond 3 hops is refused', () async {
      var n = 0;
      final client = _Scripted(
        (_) => _resp(
          302,
          headers: {'location': 'https://s.example.com/${n++}.mp3'},
        ),
      );
      await expectLater(
        resolveRadioStream(
          Uri.parse('https://s.example.com/0.mp3'),
          client: client,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(client.requests, hasLength(4));
    });

    test('endless audio body does not stall the header verdict', () async {
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);
      final client = _Scripted(
        (_) => _resp(
          200,
          headers: {'content-type': 'audio/aac'},
          body: controller.stream,
        ),
      );
      final uri = await resolveRadioStream(
        Uri.parse('https://stream.example.com/live'),
        client: client,
      ).timeout(const Duration(seconds: 5));
      expect(uri.path, '/live');
    });
  });
}
