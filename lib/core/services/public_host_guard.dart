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

/// Cloud metadata addresses are never opt-in-able, in any spelling
/// (IPv4-mapped/translated forms unwrap to these bytes first).
bool _isMetadataBytes(List<int> bytes) {
  if (bytes.length == 4) {
    return (bytes[0] == 169 &&
            bytes[1] == 254 &&
            bytes[2] == 169 &&
            bytes[3] == 254) ||
        (bytes[0] == 169 &&
            bytes[1] == 254 &&
            bytes[2] == 170 &&
            bytes[3] == 2) ||
        (bytes[0] == 100 &&
            bytes[1] == 100 &&
            bytes[2] == 100 &&
            bytes[3] == 200);
  }
  // fd00:ec2::254 (EC2 IPv6 metadata).
  return bytes.length == 16 &&
      bytes[0] == 0xfd &&
      bytes[1] == 0 &&
      bytes[2] == 0x0e &&
      bytes[3] == 0xc2 &&
      bytes.sublist(4, 14).every((byte) => byte == 0) &&
      bytes[14] == 0x02 &&
      bytes[15] == 0x54;
}

List<int> _unwrappedBytes(InternetAddress address) {
  final bytes = address.rawAddress;
  if (bytes.length == 16 &&
      bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff) {
    return bytes.sublist(12); // ::ffff:a.b.c.d
  }
  if (bytes.length == 16 &&
      bytes.take(8).every((byte) => byte == 0) &&
      bytes[8] == 0xff &&
      bytes[9] == 0xff &&
      bytes[10] == 0 &&
      bytes[11] == 0) {
    return bytes.sublist(12); // ::ffff:0:a.b.c.d
  }
  return bytes;
}

/// Loopback, link-local, multicast, unspecified and metadata addresses
/// can never be reached through a private-host opt-in, however the
/// opt-in or the DNS answer spells them.
bool isNeverOptInAddress(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return true;
  }
  final bytes = _unwrappedBytes(address);
  if (_isMetadataBytes(bytes) || bytes.every((byte) => byte == 0)) {
    return true;
  }
  if (bytes.length == 4) {
    return bytes[0] == 127 || // loopback /8, not just 127.0.0.1
        (bytes[0] == 169 && bytes[1] == 254) || // link-local
        bytes[0] >= 224; // multicast + reserved class E
  }
  // NAT64 well-known prefix embedding a never-opt-in IPv4 address.
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b &&
      bytes.sublist(4, 12).every((byte) => byte == 0)) {
    return isNeverOptInAddress(
      InternetAddress.fromRawAddress(Uint8List.fromList(bytes.sublist(12))),
    );
  }
  return (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) || // fe80::/10
      bytes[0] == 0xff; // multicast
}

/// Genuinely private ranges a LAN opt-in may reach: RFC1918, CGNAT
/// (Tailscale) and ULA. Reserved/documentation/benchmark/discard and
/// transition ranges are private for the guard but never opt-in-able.
bool _isOptInPrivateAddress(InternetAddress address) {
  final bytes = _unwrappedBytes(address);
  if (_isMetadataBytes(bytes)) return false;
  if (bytes.length == 4) {
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] & 0xf0 == 16) ||
        (bytes[0] == 192 && bytes[1] == 168) ||
        (bytes[0] == 100 && bytes[1] & 0xc0 == 64);
  }
  return (bytes[0] & 0xfe) == 0xfc; // ULA fc00::/7
}

bool _optInLiteralAllowed(InternetAddress address) =>
    !isNeverOptInAddress(address) &&
    (!isPrivateAddress(address) || _isOptInPrivateAddress(address));

/// RFC 5952 canonical IPv6 text (Dart's InternetAddress.address and
/// Uri.host keep the typed expansion, so fd00:0:0:0::1 would never
/// string-match an opt-in written fd00::1 without this).
String _canonicalIpv6(List<int> bytes) {
  String dotted(int offset) => bytes.sublist(offset, offset + 4).join('.');
  if (bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff) {
    return '::ffff:${dotted(12)}';
  }
  if (bytes.take(8).every((byte) => byte == 0) &&
      bytes[8] == 0xff &&
      bytes[9] == 0xff &&
      bytes[10] == 0 &&
      bytes[11] == 0) {
    return '::ffff:0:${dotted(12)}';
  }
  final groups = [
    for (var i = 0; i < 16; i += 2) (bytes[i] << 8) | bytes[i + 1],
  ];
  var bestStart = -1;
  var bestLength = 0;
  var runStart = -1;
  var runLength = 0;
  for (var i = 0; i < 8; i++) {
    if (groups[i] == 0) {
      if (runStart < 0) runStart = i;
      runLength++;
      if (runLength > bestLength) {
        bestStart = runStart;
        bestLength = runLength;
      }
    } else {
      runStart = -1;
      runLength = 0;
    }
  }
  if (bestLength < 2) bestStart = -1; // never compress a single group
  final out = StringBuffer();
  var i = 0;
  while (i < 8) {
    if (i == bestStart) {
      out.write('::');
      i += bestLength;
      if (i >= 8) break;
      continue;
    }
    if (out.isNotEmpty && !out.toString().endsWith(':')) out.write(':');
    out.write(groups[i].toRadixString(16));
    i++;
  }
  final text = out.toString();
  return text.isEmpty ? '::' : text;
}

/// Canonical form of one private-host opt-in entry, or null when the
/// entry must be refused: empty/bracketed non-IPv6 (`[]`, `[nas]`),
/// non-canonical numeric forms (leading zeros, short/hex/integer IPv4),
/// loopback/link-local/metadata/localhost, reserved ranges, and DNS
/// names whose labels are not strict LDH (1-63 chars, alnum edges,
/// no underscore, no numeric/hex final label).
String? canonicalOptInHost(String raw) {
  var host = raw.trim().toLowerCase();
  if (host.isEmpty || host.length > 255) return null;
  if (RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(host)) return null;
  if (host.startsWith('[') || host.endsWith(']')) {
    if (!host.startsWith('[') || !host.endsWith(']') || host.length < 4) {
      return null;
    }
    final inner = host.substring(1, host.length - 1);
    final parsed = InternetAddress.tryParse(inner);
    if (parsed == null ||
        parsed.type != InternetAddressType.IPv6 ||
        inner.contains('%') ||
        !_optInLiteralAllowed(parsed)) {
      return null;
    }
    return _canonicalIpv6(parsed.rawAddress);
  }
  var trailingDot = false;
  if (host.endsWith('.')) {
    trailingDot = true;
    host = host.substring(0, host.length - 1);
    if (host.isEmpty || host.endsWith('.')) return null;
  }
  if (host.contains(':')) {
    if (trailingDot || host.contains('%')) return null;
    final parsed = InternetAddress.tryParse(host);
    if (parsed == null ||
        parsed.type != InternetAddressType.IPv6 ||
        !_optInLiteralAllowed(parsed)) {
      return null;
    }
    return _canonicalIpv6(parsed.rawAddress);
  }
  if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
    // Only a canonical dotted quad may pass; 127.1, 0177.0.0.1,
    // 2130706433 and friends are refused, trailing dot included.
    if (trailingDot) return null;
    final parts = host.split('.');
    if (parts.length != 4) return null;
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null ||
          value > 255 ||
          part != '$value' ||
          (part.length > 1 && part.startsWith('0'))) {
        return null;
      }
    }
    final parsed = InternetAddress.tryParse(host);
    if (parsed == null || !_optInLiteralAllowed(parsed)) return null;
    return host;
  }
  if (host.length > 253) return null;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host == 'metadata.google.internal' ||
      host.endsWith('.metadata.google.internal') ||
      host == 'metadata.google.com' ||
      host.endsWith('.metadata.google.com')) {
    return null;
  }
  final labels = host.split('.');
  for (final label in labels) {
    if (label.length > 63 ||
        !RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(label)) {
      return null;
    }
  }
  final last = labels.last;
  if (RegExp(r'^[0-9]+$').hasMatch(last) ||
      RegExp(r'^0x[0-9a-f]+$').hasMatch(last) ||
      (labels.length == 1 && RegExp(r'^0x[0-9a-f]+$').hasMatch(host))) {
    return null; // numeric/hex final label: a disguised IP form
  }
  return host;
}

/// True when [host] exactly matches a canonical opt-in entry. Both
/// sides canonicalize, so expanded/bracketed IPv6 and trailing-dot
/// names match their stored form; invalid entries match nothing.
bool isAllowedPrivateHost(Set<String> allowed, String host) {
  final target = canonicalOptInHost(host);
  if (target == null) return false;
  return allowed.any((entry) => canonicalOptInHost(entry) == target);
}

/// DNS-answer fence for pinned fetches. An opt-in never authorizes
/// loopback/link-local/multicast/metadata answers; a private name
/// must answer only with opt-in private addresses, and a public name
/// gains no private privilege at all (rebinding fence) even when the
/// user listed it.
bool pinnedDnsAnswersAllowed(
  String host,
  List<InternetAddress> addresses, {
  bool allowLoopback = false,
  bool allowedPrivate = false,
}) {
  if (addresses.isEmpty) return false;
  const loopbackNames = {'localhost', '127.0.0.1', '::1'};
  if (allowLoopback && loopbackNames.contains(host.toLowerCase())) {
    return addresses.every((a) => a.isLoopback || _unwrappedBytes(a)[0] == 127);
  }
  if (addresses.any(isNeverOptInAddress)) return false;
  bool isPublic(InternetAddress a) =>
      !isPrivateAddress(a) && !isNeverOptInAddress(a);
  if (!allowedPrivate) return addresses.every(isPublic);
  final literal = InternetAddress.tryParse(host);
  if (literal != null) {
    final wanted = _unwrappedBytes(literal).join(',');
    return addresses.every((a) => _unwrappedBytes(a).join(',') == wanted);
  }
  if (isPrivateHost(host)) return addresses.every(_isOptInPrivateAddress);
  return addresses.every(isPublic);
}

/// True only for an https URL without credentials on a public host
/// (any port, as upstream). There is deliberately no private opt-in
/// here: the callers are server-side fetches (push relay/endpoint),
/// and the phone user's LAN opt-in must never authorize the server
/// to reach its own private network.
bool isPublicHttpsUrl(String? raw) {
  if (raw == null || raw.isEmpty || raw.length > 4096) return false;
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) return false;
  final uri = Uri.tryParse(raw);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !isPrivateHost(uri.host);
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
  final allowedPrivate = isAllowedPrivateHost(allowedPrivateHosts, uri.host);
  if (isLoopback && !allowLoopback) {
    throw const SocketException('loopback host refused');
  }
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
    if (!pinnedDnsAnswersAllowed(
      uri.host,
      addresses,
      allowLoopback: allowLoopback,
      allowedPrivate: allowedPrivate,
    )) {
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
/// hosts are refused either way, phone opt-in included.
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
  // No phone opt-in here: the connector fetches the relay server-side,
  // so a LAN host the phone user listed must not authorize the server
  // to reach its private network. Public relay keeps a40dce31
  // semantics: https port 443 only.
  return (!uri.hasPort || uri.port == 443) && isPublicHttpsUrl(raw);
}
