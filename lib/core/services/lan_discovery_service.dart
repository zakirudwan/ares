import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../src/rust/api/lan_terminal.dart' as rust_lt;

/// Rust-only fail-loud: native failure/decline is a contract breach.
class LanDiscoveryPlanError extends StateError {
  LanDiscoveryPlanError(super.message);
}

typedef DiscoveryAddressResolver = Future<List<InternetAddress>> Function();

/// Explicit, unauthenticated discovery only. Never runs during app startup.
///
/// Probe at most four private IPv4 /24 neighbourhoods, not entire interface
/// networks (dart:io does not expose their netmasks). IPv6 has no practical
/// equivalent sweep: only the interface's exact address is probed; never invent
/// neighbours by replacing the suffix of a compressed or scoped address.
class LanDiscoveryService {
  LanDiscoveryService({
    DiscoveryAddressResolver? resolveAddresses,
    http.Client Function()? clientFactory,
    this.port = 8642,
    this.concurrency = 64,
    this.maxHosts = 1016,
    this.probeTimeout = const Duration(seconds: 2),
    this.scanTimeout = const Duration(seconds: 30),
    this.probePath = '/health',
    this.matcher,
    this.labeler,
    this.extraPorts = const [],
    this.extraTargets = const [],
  }) : _resolveAddresses = resolveAddresses ?? _localAddresses,
       _clientFactory = clientFactory ?? http.Client.new {
    bool invalid;
    try {
      invalid =
          rust_lt.lanLimitsCode(
            port: port,
            concurrency: concurrency,
            maxHosts: maxHosts,
            probeMicros: probeTimeout.inMicroseconds.toDouble(),
            scanMicros: scanTimeout.inMicroseconds.toDouble(),
            extraPorts: extraPorts,
            extraTargetPorts: [for (final t in extraTargets) t.port],
          ) ==
          0;
    } catch (e) {
      throw LanDiscoveryPlanError('native failure: $e');
    }
    if (invalid) {
      throw ArgumentError('Invalid discovery limits');
    }
  }

  final DiscoveryAddressResolver _resolveAddresses;
  final http.Client Function() _clientFactory;
  final int port;
  final int concurrency;
  final int maxHosts;
  final Duration probeTimeout;
  final Duration scanTimeout;

  /// The unauthenticated path probed on each host. `/health` finds API
  /// servers; `/api/status` finds dashboards (single sign-in).
  final String probePath;

  /// Decides whether a probe body is a Hermes server; defaults to the API
  /// server's `/health` identity.
  final bool Function(String body)? matcher;

  /// Names a found server; defaults to [guessLabel].
  final String Function(String host, String body)? labeler;

  /// More ports swept on the local network besides [port], e.g. a custom
  /// dashboard port. Each doubles the sweep, so at most three.
  final List<int> extraPorts;

  /// Exact hosts probed before the sweep: addresses the phone already knows
  /// (saved connections, Tailscale names/IPs) that a /24 sweep cannot find.
  final List<DiscoveryTarget> extraTargets;

  _DiscoveryRun? _run;

  /// Every (host, port) pair one run probes, in order: [extraTargets] first,
  /// then the local sweep on [port] and [extraPorts]. Deduplicated.
  List<DiscoveryTarget> candidateTargets(List<InternetAddress> addresses) {
    final hosts = candidateHosts(addresses);
    List<String>? plan;
    try {
      plan = rust_lt.lanCandidateTargets(
        extraHosts: [for (final t in extraTargets) t.host],
        extraTargetPorts: [for (final t in extraTargets) t.port],
        port: port,
        extraPorts: extraPorts,
        hosts: hosts,
      );
      if (plan.length == 1 && plan.first == '-1') plan = null;
    } catch (e) {
      throw LanDiscoveryPlanError('native failure: $e');
    }
    if (plan != null) {
      final bound =
          extraTargets.length + hosts.length * (1 + extraPorts.length);
      final seen = <String>{};
      final out = <DiscoveryTarget>[];
      for (final row in plan) {
        final cut = row.lastIndexOf('|');
        final targetPort = cut > 0
            ? int.tryParse(row.substring(cut + 1))
            : null;
        if (cut <= 0 ||
            targetPort == null ||
            targetPort < 1 ||
            targetPort > 65535 ||
            row.substring(cut + 1) != targetPort.toString() ||
            !seen.add('${row.substring(0, cut).toLowerCase()}|$targetPort')) {
          throw LanDiscoveryPlanError('malformed target plan');
        }
        out.add(DiscoveryTarget(row.substring(0, cut), targetPort));
      }
      final allowed = <String>{
        for (final t in extraTargets) '${t.host.toLowerCase()}|${t.port}',
        for (final p in {port, ...extraPorts})
          for (final host in hosts) '${host.toLowerCase()}|$p',
      };
      if (out.length > bound ||
          out.any(
            (t) => !allowed.contains('${t.host.toLowerCase()}|${t.port}'),
          )) {
        throw LanDiscoveryPlanError('target plan not subset');
      }
      return out;
    }
    final seen = <String>{};
    final out = <DiscoveryTarget>[];
    void add(DiscoveryTarget t) {
      if (seen.add('${t.host.toLowerCase()}|${t.port}')) out.add(t);
    }

    extraTargets.forEach(add);
    for (final p in {port, ...extraPorts}) {
      for (final host in hosts) {
        add(DiscoveryTarget(host, p));
      }
    }
    return out;
  }

  /// Discovery of Hermes dashboards (the single sign-in address), probing
  /// the public `GET /api/status` on [port] (9119 by default).
  factory LanDiscoveryService.dashboards({
    int port = 9119,
    List<int> extraPorts = const [],
    List<DiscoveryTarget> extraTargets = const [],
    DiscoveryAddressResolver? resolveAddresses,
    http.Client Function()? clientFactory,
  }) {
    List<int> ports;
    int timeoutSeconds;
    try {
      ports = rust_lt.lanDashboardPorts(port: port, extraPorts: extraPorts);
      timeoutSeconds = rust_lt.lanDashboardTimeout(
        extraEmpty: extraPorts.isEmpty,
      );
      if (ports.length > extraPorts.length ||
          ports.toSet().length != ports.length ||
          ports.any((p) => p == port || !extraPorts.contains(p)) ||
          (timeoutSeconds != 30 && timeoutSeconds != 50)) {
        throw LanDiscoveryPlanError('malformed dashboard plan');
      }
    } catch (e) {
      throw LanDiscoveryPlanError('native failure: $e');
    }
    return LanDiscoveryService(
      port: port,
      extraPorts: ports,
      extraTargets: extraTargets,
      // A second port doubles the sweep; give it the time to finish.
      scanTimeout: Duration(seconds: timeoutSeconds),
      resolveAddresses: resolveAddresses,
      clientFactory: clientFactory,
      probePath: '/api/status',
      matcher: looksLikeDashboard,
      labeler: (host, body) {
        try {
          final data = jsonDecode(body);
          final version = data is Map ? data['version'] : null;
          try {
            final labelPlan = rust_lt.lanVersionLabel(
              parseOk: true,
              isMap: data is Map,
              versionIsString: version is String,
              version: version is String ? version : '',
              host: host,
            );
            if (labelPlan.length != 2 ||
                (labelPlan.first != '0' && labelPlan.first != '1')) {
              throw LanDiscoveryPlanError('malformed version label plan');
            }
            return labelPlan[1];
          } catch (e) {
            throw LanDiscoveryPlanError('native failure: $e');
          }
        } on FormatException {
          // Optional label.
        }
        return 'Hermes ($host)';
      },
    );
  }

  /// Whether [body] is a Hermes dashboard's `/api/status`.
  static bool looksLikeDashboard(String body) {
    try {
      final data = jsonDecode(body);
      try {
        return rust_lt.lanDashboardBodyCode(
              parseOk: true,
              isMap: data is Map<String, dynamic>,
              versionIsString:
                  data is Map<String, dynamic> && data['version'] is String,
              hasAuth:
                  data is Map<String, dynamic> &&
                  data.containsKey('auth_required'),
              hasGateway:
                  data is Map<String, dynamic> &&
                  data.containsKey('gateway_running'),
            ) ==
            1;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
    } on FormatException {
      return false;
    }
  }

  /// Stops active requests and prevents queued hosts/fallbacks from starting.
  void cancel() => _run?.cancel();

  Future<List<DiscoveredHermesServer>> discover() async {
    if (_run != null) throw StateError('Discovery is already running');
    final run = _DiscoveryRun();
    _run = run;
    var timedOut = false;
    final timer = Timer(scanTimeout, () {
      timedOut = true;
      run.cancel();
    });
    final found = <DiscoveredHermesServer>[];
    try {
      final addresses = await Future.any<List<InternetAddress>>([
        _resolveAddresses(),
        run.cancelled.future.then((_) => <InternetAddress>[]),
      ]);
      final targets = candidateTargets(addresses).iterator;
      Future<void> worker() async {
        while (!run.isCancelled && targets.moveNext()) {
          final t = targets.current;
          final server = await _probeHost(t.host, run, t.port);
          if (!run.isCancelled && server != null) found.add(server);
        }
      }

      await Future.wait(List.generate(concurrency, (_) => worker()));
      if (timedOut) throw TimeoutException('LAN discovery timed out');
      List<int>? order;
      try {
        order = rust_lt.lanSortIndices(
          hosts: [for (final s in found) s.host],
          ports: [for (final s in found) s.port],
        );
        if (order.length == 1 && order.first == -1) order = null;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
      if (order != null) {
        if (order.length != found.length ||
            order.toSet().length != order.length ||
            order.any((i) => i < 0 || i >= found.length)) {
          throw LanDiscoveryPlanError('malformed sort plan');
        }
        final sorted = [for (final i in order) found[i]];
        found
          ..clear()
          ..addAll(sorted);
      } else {
        found.sort((a, b) {
          final byHost = a.host.compareTo(b.host);
          return byHost != 0 ? byHost : a.port.compareTo(b.port);
        });
      }
      return run.isCancelled ? [] : found;
    } finally {
      timer.cancel();
      run.cancel();
      _run = null;
    }
  }

  /// Stable, deduplicated and bounded before any network request is made.
  List<String> candidateHosts(List<InternetAddress> addresses) {
    List<String>? plan;
    try {
      plan = rust_lt.lanCandidateHosts(
        maxHosts: maxHosts,
        rows: [
          for (final a in addresses)
            '${a.type == InternetAddressType.IPv4 ? 4 : 6}|${a.isLoopback ? 1 : 0}|${a.isMulticast ? 1 : 0}|${a.rawAddress.join(',')}|${a.address}',
        ],
      );
      if (plan.length == 1 && plan.first == '-1') plan = null;
    } catch (e) {
      throw LanDiscoveryPlanError('native failure: $e');
    }
    if (plan != null) {
      final allowed = <String>{};
      for (final address in addresses) {
        if (address.isLoopback || address.isMulticast) continue;
        final bytes = address.rawAddress;
        if (address.type == InternetAddressType.IPv4) {
          final private =
              bytes[0] == 10 ||
              (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
              (bytes[0] == 192 && bytes[1] == 168) ||
              (bytes[0] == 169 && bytes[1] == 254);
          if (!private) continue;
          final prefix = bytes.take(3).join('.');
          for (var i = 1; i < 255; i++) {
            allowed.add('$prefix.$i');
          }
        } else if (address.type == InternetAddressType.IPv6 &&
            bytes.any((b) => b != 0)) {
          allowed.add(address.address);
        }
      }
      if (plan.length > maxHosts ||
          plan.toSet().length != plan.length ||
          plan.any((host) => !allowed.contains(host))) {
        throw LanDiscoveryPlanError('malformed host plan');
      }
      return plan;
    }
    final hosts = <String>{};
    final prefixes = <String>{};
    for (final address in addresses) {
      if (address.isLoopback || address.isMulticast) continue;
      final bytes = address.rawAddress;
      if (address.type == InternetAddressType.IPv4) {
        final private =
            bytes[0] == 10 ||
            (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
            (bytes[0] == 192 && bytes[1] == 168) ||
            (bytes[0] == 169 && bytes[1] == 254);
        if (!private) continue;
        final prefix = bytes.take(3).join('.');
        if (!prefixes.add(prefix)) continue;
        for (var i = 1; i < 255 && hosts.length < maxHosts; i++) {
          hosts.add('$prefix.$i');
        }
      } else if (address.type == InternetAddressType.IPv6 &&
          bytes.any((b) => b != 0)) {
        // Store raw hosts, not URI bracket syntax; Uri handles IPv6 brackets.
        hosts.add(address.address);
      }
      if (hosts.length >= maxHosts) break;
    }
    return hosts.toList();
  }

  Future<DiscoveredHermesServer?> _probeHost(
    String host,
    _DiscoveryRun run, [
    int? atPort,
  ]) async {
    final port = atPort ?? this.port;
    for (final scheme in ['http', 'https']) {
      if (run.isCancelled) return null;
      final client = _clientFactory();
      run.clients.add(client);
      final expired = Completer<String?>();
      final probeTimer = Timer(probeTimeout, () => expired.complete(null));
      try {
        final uri = Uri(
          scheme: scheme,
          host: host,
          port: port,
          path: probePath,
        );
        final body = await Future.any<String?>([
          _readHealth(client, uri),
          expired.future,
          run.cancelled.future.then((_) => null),
        ]);
        if (body != null && (matcher ?? looksLikeHermes)(body)) {
          return DiscoveredHermesServer(
            host: host,
            port: port,
            useHttps: scheme == 'https',
            label: (labeler ?? guessLabel)(host, body),
          );
        }
      } on Exception catch (_) {
        // Includes offline hosts, malformed responses and TLS verification
        // failures. Default client trust is retained; never bypass TLS checks.
      } finally {
        probeTimer.cancel();
        run.clients.remove(client);
        client.close();
      }
    }
    return null;
  }

  Future<String?> _readHealth(http.Client client, Uri uri) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    final response = await client.send(request);
    bool badStatus;
    try {
      badStatus = rust_lt.lanReadStatusCode(status: response.statusCode) == 0;
    } catch (e) {
      throw LanDiscoveryPlanError('native failure: $e');
    }
    if (badStatus) return null;
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      bool tooBig;
      try {
        tooBig =
            rust_lt.lanChunkCode(
              current: bytes.length.toDouble(),
              chunk: chunk.length.toDouble(),
            ) ==
            1;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
      if (tooBig) return null;
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  bool looksLikeHermes(String body) {
    try {
      final data = jsonDecode(body);
      // gateway/platforms/api_server.py: APIServerAdapter._handle_health
      // returns {status: 'ok', platform: 'hermes-agent', version: ...}.
      // Identity + health are required; version is deliberately extensible.
      try {
        return rust_lt.lanHermesBodyCode(
              parseOk: true,
              isMap: data is Map<String, dynamic>,
              statusOk: data is Map<String, dynamic> && data['status'] == 'ok',
              platformOk:
                  data is Map<String, dynamic> &&
                  data['platform'] == 'hermes-agent',
            ) ==
            1;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
    } on FormatException {
      return false;
    }
  }

  String guessLabel(String host, String body) {
    try {
      final data = jsonDecode(body);
      final name = data is Map<String, dynamic> ? data['name'] : null;
      List<String>? plan;
      try {
        plan = rust_lt.lanNameLabel(
          parseOk: true,
          isMap: data is Map<String, dynamic>,
          nameIsString: name is String,
          name: name is String ? name : '',
          host: host,
        );
        if (plan.length == 1 && plan.first == '-1') plan = null;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
      if (plan != null) {
        if (plan.length != 2 || (plan.first != '0' && plan.first != '1')) {
          throw LanDiscoveryPlanError('malformed name label plan');
        }
        return plan[1];
      }
      if (name is String && name.trim().isNotEmpty) return '$name ($host)';
    } on FormatException {
      // Optional label; never assume a JSON object's shape.
    }
    return 'Hermes ($host)';
  }

  static Future<List<InternetAddress>> _localAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(includeLoopback: false);
      return interfaces.expand((iface) => iface.addresses).toList();
    } on SocketException {
      return [];
    } on OSError {
      return [];
    }
  }
}

/// One exact address discovery probes.
class DiscoveryTarget {
  final String host;
  final int port;
  const DiscoveryTarget(this.host, this.port);

  @override
  bool operator ==(Object other) =>
      other is DiscoveryTarget && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

class _DiscoveryRun {
  final cancelled = Completer<void>();
  final clients = <http.Client>{};
  bool get isCancelled => cancelled.isCompleted;

  void cancel() {
    if (isCancelled) return;
    cancelled.complete();
    for (final client in clients.toList()) {
      client.close();
    }
  }
}

class DiscoveredHermesServer {
  final String host;
  final int port;
  final bool useHttps;
  final String label;

  const DiscoveredHermesServer({
    required this.host,
    required this.port,
    required this.useHttps,
    required this.label,
  });

  String get connectionUrl => Uri(
    scheme: () {
      try {
        final scheme = rust_lt.lanScheme(useHttps: useHttps);
        if (scheme != 'http' && scheme != 'https') {
          throw LanDiscoveryPlanError('malformed scheme');
        }
        return scheme;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
    }(),
    host: host,
    port: port,
  ).toString();

  String get displayName => Uri(
    scheme: () {
      try {
        final scheme = rust_lt.lanScheme(useHttps: useHttps);
        if (scheme != 'http' && scheme != 'https') {
          throw LanDiscoveryPlanError('malformed scheme');
        }
        return scheme;
      } catch (e) {
        throw LanDiscoveryPlanError('native failure: $e');
      }
    }(),
    host: host,
    port: port,
  ).authority;
}
