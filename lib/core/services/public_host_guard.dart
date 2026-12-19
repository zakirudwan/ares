import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Shared SSRF guard for public-URL fetches (embeds, reader, push relay,
/// remote files): private/loopback/link-local/reserved hosts and DNS
/// answers are refused, and sockets are pinned to validated addresses
/// while TLS SNI/cert still use the original host.

bool isPrivateAddress(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return true;
  }
  var bytes = address.rawAddress;
  // Unwrap IPv4-mapped ::ffff:a.b.c.d.
  if (bytes.length == 16 &&
      bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff) {
    bytes = bytes.sublist(12);
  }
  // IPv4-translated ::ffff:0:a.b.c.d.
  if (bytes.length == 16 &&
      bytes.take(8).every((byte) => byte == 0) &&
      bytes[8] == 0xff &&
      bytes[9] == 0xff &&
      bytes[10] == 0 &&
      bytes[11] == 0) {
    bytes = bytes.sublist(12);
  }
  if (bytes.length == 4) {
    return bytes[0] == 0 ||
        bytes[0] == 10 ||
        bytes[0] >= 240 ||
        (bytes[0] == 127) ||
        (bytes[0] == 172 && bytes[1] & 0xf0 == 16) ||
        (bytes[0] == 192 && (bytes[1] == 168 || bytes[1] == 0)) ||
        (bytes[0] == 100 && bytes[1] & 0xc0 == 64) ||
        (bytes[0] == 198 && bytes[1] & 0xfe == 18) ||
        (bytes[0] == 169 && bytes[1] == 254) ||
        (bytes[0] == 192 && bytes[1] == 0 && bytes[2] == 2) ||
        (bytes[0] == 198 && bytes[1] == 51 && bytes[2] == 100) ||
        (bytes[0] == 203 && bytes[1] == 0 && bytes[2] == 113) ||
        (bytes[0] == 192 && bytes[1] == 88 && bytes[2] == 99);
  }
  if (bytes.length == 16) {
    bool embeddedPrivate(int offset) => isPrivateAddress(
      InternetAddress.fromRawAddress(
        Uint8List.fromList(bytes.sublist(offset, offset + 4)),
      ),
    );
    // NAT64 well-known 64:ff9b::/96 and IPv4-compatible ::a.b.c.d.
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x64 &&
        bytes[2] == 0xff &&
        bytes[3] == 0x9b &&
        bytes.sublist(4, 12).every((byte) => byte == 0)) {
      return embeddedPrivate(12);
    }
    if (bytes.sublist(0, 12).every((byte) => byte == 0)) {
      return embeddedPrivate(12);
    }
    if (bytes[0] == 0x20 &&
        bytes[1] == 0x01 &&
        bytes[2] == 0 &&
        bytes[3] == 0) {
      return true; // Teredo 2001::/32
    }
    if (bytes[8] == 0 &&
        bytes[9] == 0 &&
        bytes[10] == 0x5e &&
        bytes[11] == 0xfe) {
      return true; // ISATAP IID embeds an IPv4 address
    }
    if (bytes[0] == 0x01 && bytes.sublist(1, 8).every((byte) => byte == 0)) {
      return true; // discard-only 100::/64
    }
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x64 &&
        bytes[2] == 0xff &&
        bytes[3] == 0x9b &&
        bytes[4] == 0x00 &&
        bytes[5] == 0x01) {
      return true; // local-use NAT64 64:ff9b:1::/48
    }
  }
  return bytes.every((byte) => byte == 0) ||
      (bytes[0] & 0xfe) == 0xfc ||
      (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0xc0) ||
      (bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          bytes[2] == 0x0d &&
          bytes[3] == 0xb8) ||
      (bytes[0] == 0x20 && bytes[1] == 0x02) ||
      // Benchmarking 2001:2::/48, ORCHID 2001:10::/28 + ORCHIDv2 2001:20::/28,
      // documentation 3fff::/20, SRv6 SIDs 5f00::/16.
      (bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          bytes[2] == 0x00 &&
          bytes[3] == 0x02) ||
      (bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          bytes[2] == 0x00 &&
          ((bytes[3] & 0xf0) == 0x20 || (bytes[3] & 0xf0) == 0x10)) ||
      (bytes[0] == 0x3f && (bytes[1] & 0xf0) == 0xf0) ||
      (bytes[0] == 0x5f && bytes[1] == 0x00);
}

bool isPrivateHost(String host) {
  var lower = host.toLowerCase();
  while (lower.endsWith('.')) {
    lower = lower.substring(0, lower.length - 1);
  }
  if (lower == 'localhost' ||
      lower.endsWith('.localhost') ||
      lower.endsWith('.local') ||
      lower.endsWith('.lan') ||
      lower.endsWith('.home.arpa') ||
      lower.endsWith('.ts.net') ||
      lower == 'ts.net' ||
      lower == 'home.arpa' ||
      lower.endsWith('.internal') ||
      (!lower.contains('.') && !lower.contains(':'))) {
    return true;
  }
  // Numeric-only host forms (2130706433, 0x7f000001, 127.1) resolve
  // platform-dependently; refuse them outright.
  if (RegExp(r'^[0-9.]+$').hasMatch(lower) ||
      RegExp(r'^0x[0-9a-f]+$').hasMatch(lower) ||
      RegExp(
        r'^(0x[0-9a-f]+|[0-9]+)(\.(0x[0-9a-f]+|[0-9]+))+$',
      ).hasMatch(lower)) {
    // Only canonical dotted-quad / IP literal may pass; octal or
    // leading-zero forms (0177.0.0.1) are parsed differently by
    // inet_aton-style fetchers, so refuse them outright.
    final parts = lower.split('.');
    final canonical =
        parts.length == 4 &&
        parts.every(
          (part) =>
              part == '${int.tryParse(part)}' &&
              (part == '0' || !part.startsWith('0')),
        );
    if (!canonical && !lower.contains(':')) return true;
    final parsed = InternetAddress.tryParse(lower);
    return parsed == null || isPrivateAddress(parsed);
  }
  final address = InternetAddress.tryParse(host);
  if (address == null) {
    // Zone-id / malformed IP literal: fail closed, not a DNS name.
    return host.contains(':') || host.contains('%');
  }
  return isPrivateAddress(address);
}

bool _allowedPrivate(Set<String> allowed, String host) {
  String norm(String h) {
    var v = h.toLowerCase();
    while (v.endsWith('.')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  final target = norm(host);
  return allowed.any((entry) => norm(entry) == target);
}

/// True only for an https URL without credentials on a public host
/// (any port, as upstream), or on an exact host the operator opted in
/// via [allowedPrivateHosts] (allowed_private pattern: default empty,
/// exact host only, https still required).
bool isPublicHttpsUrl(
  String? raw, {
  Set<String> allowedPrivateHosts = const {},
}) {
  if (raw == null || raw.isEmpty || raw.length > 4096) return false;
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) return false;
  final uri = Uri.tryParse(raw);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      (!isPrivateHost(uri.host) ||
          _allowedPrivate(allowedPrivateHosts, uri.host));
}

/// Relay URL fence: public https, or the exact server loopback relay
/// bind `http://127.0.0.1:8651` (optional bare `/` path only). Any
/// other loopback/private host, port, path, query or fragment is
/// refused so a server-reported relay_url cannot aim the connector
/// at arbitrary local services.
bool isRelayUrlAllowed(String? raw) {
  if (raw == null || raw.isEmpty || raw.length > 4096) return false;
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) return false;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    return false;
  }
  if (uri.host == '127.0.0.1') {
    return uri.scheme == 'http' &&
        uri.hasPort &&
        uri.port == 8651 &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }
  return isPublicHttpsUrl(raw);
}

/// HttpClient connectionFactory pinning DNS to validated public
/// addresses. [allowLoopback] permits an exact loopback host (reader
/// http loopback / local dev) and nothing else private.
Future<ConnectionTask<Socket>> pinnedPublicConnectionFactory(
  Uri uri,
  String? proxyHost,
  int? proxyPort, {
  bool allowLoopback = false,
  Set<String> allowedPrivateHosts = const {},
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (timeout <= Duration.zero) {
    throw ArgumentError.value(timeout, 'timeout', 'Must be positive');
  }
  if (proxyHost != null || proxyPort != null) {
    throw const SocketException('public fetch refuses proxies');
  }
  const loopback = {'localhost', '127.0.0.1', '::1'};
  final isLoopback = loopback.contains(uri.host.toLowerCase());
  if (uri.scheme != 'https' && !(allowLoopback && isLoopback)) {
    throw const SocketException('public fetch requires https');
  }
  final allowedPrivate = _allowedPrivate(allowedPrivateHosts, uri.host);
  if (!isLoopback && isPrivateHost(uri.host) && !allowedPrivate) {
    throw const SocketException('private host refused');
  }
  final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
  final clock = Stopwatch()..start();
  Duration remaining() => timeout - clock.elapsed;
  var cancelled = false;
  ConnectionTask<Socket>? attempt;
  Socket? raw;
  Future<Socket> connect() async {
    final lookupBudget = remaining() ~/ 2;
    final cap = lookupBudget < const Duration(seconds: 2)
        ? lookupBudget
        : const Duration(seconds: 2);
    final addresses = await InternetAddress.lookup(uri.host).timeout(
      cap,
      onTimeout: () =>
          throw const SocketException('pinned DNS lookup timed out'),
    );
    if (cancelled) throw const SocketException('cancelled');
    if (addresses.isEmpty ||
        (allowLoopback && isLoopback
            ? addresses.any((a) => !a.isLoopback)
            : !allowedPrivate && addresses.any(isPrivateAddress))) {
      throw const SocketException('private address refused');
    }
    final seen = <String>{};
    final candidates = [
      for (final a in addresses)
        if (seen.add(a.address)) a,
    ].take(8).toList();
    Object? lastError;
    for (var i = 0; i < candidates.length; i++) {
      if (cancelled) throw const SocketException('cancelled');
      final left = remaining();
      if (left <= Duration.zero) break;
      final budget =
          (i == candidates.length - 1 || left <= const Duration(seconds: 3))
          ? left
          : const Duration(seconds: 3);
      try {
        attempt = await Socket.startConnect(candidates[i], port);
        final socket = await attempt!.socket.timeout(
          budget,
          onTimeout: () {
            attempt?.cancel();
            throw const SocketException('pinned connect timed out');
          },
        );
        raw = socket;
        if (cancelled) {
          socket.destroy();
          throw const SocketException('cancelled');
        }
        if (uri.scheme != 'https') return socket;
        final tlsLeft = remaining();
        if (tlsLeft <= Duration.zero) {
          socket.destroy();
          throw const SocketException('pinned connection timed out');
        }
        try {
          return await SecureSocket.secure(socket, host: uri.host).timeout(
            tlsLeft,
            onTimeout: () {
              socket.destroy();
              throw const SocketException('pinned TLS timed out');
            },
          );
        } catch (e) {
          socket.destroy();
          if (e is CertificateException) rethrow;
          lastError = e;
        }
      } on CertificateException {
        rethrow;
      } catch (e) {
        if (cancelled) throw const SocketException('cancelled');
        lastError = e;
      }
    }
    if (remaining() <= Duration.zero) {
      throw const SocketException('pinned connection timed out');
    }
    throw lastError ?? const SocketException('pinned connect failed');
  }

  return ConnectionTask.fromSocket(connect(), () {
    cancelled = true;
    attempt?.cancel();
    raw?.destroy();
  });
}

/// Push relay URL fence: the relay legitimately runs on the server's
/// loopback (connector fetches it server-side), so exact loopback is
/// allowed; anything else must be public https. Private/LAN/metadata
/// hosts are refused either way.
bool isRelayUrlAllowed(String? raw) {
  if (raw == null || raw.isEmpty || raw.length > 4096) return false;
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) return false;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    return false;
  }
  // Exact pin: only legitimate loopback relay is http://127.0.0.1:8651
  // no path/query/fragment; other loopback = SSRF to local services.
  if (uri.host == '127.0.0.1') {
    return uri.scheme == 'http' &&
        uri.hasPort &&
        uri.port == 8651 &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }
  if (uri.host == 'localhost' || uri.host == '::1') return false;
  // Public relay branch keeps a40dce31 semantics: https port 443 only.
  return (!uri.hasPort || uri.port == 443) && isPublicHttpsUrl(raw);
}
