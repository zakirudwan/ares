import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/hermes_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

void main() {
  test('wire: NoGatewayRedirects never follows redirect, '
      'credential header never reaches target', () async {
    var targetHits = 0;
    String? leaked;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      if (req.uri.path == '/start') {
        req.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, '/target')
          ..close();
      } else {
        targetHits++;
        leaked = req.headers.value('x-secret');
        req.response
          ..statusCode = HttpStatus.ok
          ..write('target')
          ..close();
      }
    });
    final client = NoGatewayRedirects(IOClient(HttpClient()));
    addTearDown(client.close);
    final res = await client.get(
      Uri.parse('http://127.0.0.1:${server.port}/start'),
      headers: {'x-secret': 's3cr3t'},
    );
    expect(res.statusCode, HttpStatus.found);
    expect(targetHits, 0);
    expect(leaked, isNull);
  });

  test('wire: plain GET round-trips body and header casing tolerated',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      req.response
        ..headers.set('X-Custom-Header', 'v1')
        ..write('hello')
        ..close();
    });
    final client = NoGatewayRedirects(IOClient(HttpClient()));
    addTearDown(client.close);
    final res = await client.get(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    );
    expect(res.statusCode, 200);
    expect(res.body, 'hello');
    expect(res.headers['x-custom-header'], 'v1');
    expect(http.Client, isNotNull);
  });
}
