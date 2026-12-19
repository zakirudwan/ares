// Dormant leaf coverage for gateway handshake parser (cluster E, no wiring).
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/gateway_handshake.dart';
import 'package:hermes_android/nextgen/data/session_links.dart';
import 'package:hermes_android/nextgen/ui/gateway_label.dart';
import 'package:hermes_android/core/services/connection_manager.dart';

void main() {
  test('handshake parsers fail closed on malformed payloads', () {
    expect(ClientCapabilities.tryParse(null), isNull);
    expect(ClientCapabilities.tryParse('x'), isNull);
    final caps = ClientCapabilities.tryParse({
      'server_requests': ['clarify', '', 3],
      'device_bridge': true,
    });
    expect(caps?.serverRequests, {'clarify'});
    expect(caps?.deviceBridge, isTrue);
    expect(GatewayCapabilities.tryParse({}), isNull);
    expect(kMaxHelloSessions, 256);
  });

  test('session link parser rejects unsafe hrefs', () {
    expect(ngParseSessionLink('https://example.com/session/x'), isNull);
    expect(ngParseSessionLink('conduit://session/abc-1')?.id, 'abc-1');
    expect(ngParseSessionLink('conduit://session/../etc'), isNull);
  });

  test('gateway label clips to maxLabelLength', () {
    expect(ConnectionManager.maxLabelLength, 40);
    expect(ngCleanGatewayLabel('  ${'a' * 50}  '), 'a' * 40);
  });
}
