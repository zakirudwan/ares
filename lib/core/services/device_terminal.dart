import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../src/rust/api/lan_terminal.dart' as rust_lt;

final class _TermPlanError extends StateError {
  _TermPlanError(super.m);
}

T _term<T>(T Function() f) {
  try {
    return f();
  } on _TermPlanError {
    rethrow;
  } catch (e) {
    throw _TermPlanError('terminal plan: $e');
  }
}

List<int> _termResize(int c, int r) {
  final plan = _term(() => rust_lt.termResizePlan(columns: c, rows: r));
  if (plan.length != 2 ||
      plan[0] < 2 ||
      plan[0] > 2000 ||
      plan[1] < 2 ||
      plan[1] > 1000) {
    throw _TermPlanError('term resize $plan');
  }
  return plan;
}

/// Direct transports own a single child/channel. Neither one publishes a
/// service or reads gateway authentication. A broken SSH channel is not a
/// resumable shell; opening a fresh shell always requires a new gesture.
abstract interface class DeviceTerminal {
  Stream<List<int>> get output;
  void write(String text);
  void resize(int columns, int rows);
  Future<void> close();
}

class LocalTerminal implements DeviceTerminal {
  LocalTerminal._(this._process) {
    _process.stderr.drain<void>().ignore();
    _process.stdin.done.ignore();
  }
  final Process _process;
  @override
  Stream<List<int>> get output => _process.stdout;
  static bool get supported {
    final c = _term(
      () => rust_lt.termSupportedCode(
        overrideCode: supportedOverride == null
            ? -1
            : (supportedOverride! ? 1 : 0),
        windows: Platform.isWindows,
        linux: Platform.isLinux,
        macos: Platform.isMacOS,
      ),
    );
    if (c != 0 && c != 1) throw _TermPlanError('term supported $c');
    return c == 1;
  }

  /// Test-only replacement for the packaged helper and its working directory.
  @visibleForTesting
  static File? helperOverride;
  @visibleForTesting
  static Directory? directoryOverride;

  /// Test-only platform stand-in. Null follows the real desktop/mobile check.
  @visibleForTesting
  static bool? supportedOverride;

  /// Environment for the packaged helper. Windows `cmd.exe` inherits it, so
  /// it needs `SystemRoot` and a PATH that can see system commands. POSIX
  /// keeps the shell off the user's PATH.
  @visibleForTesting
  static Map<String, String> shellEnvironment({
    required String home,
    required bool windows,
    String? systemRoot,
  }) {
    final plan = _term(
      () => rust_lt.termEnvPlan(
        home: home,
        windows: windows,
        hasSystemRoot: systemRoot != null,
        systemRoot: systemRoot ?? '',
      ),
    );
    if (plan.length.isOdd) throw _TermPlanError('term env plan');
    return {for (var i = 0; i + 1 < plan.length; i += 2) plan[i]: plan[i + 1]};
  }

  static Future<LocalTerminal> start({required void Function() check}) async {
    if (!supported) throw UnsupportedError('No local shell on this platform');
    final cwd = directoryOverride ?? await getApplicationSupportDirectory();
    final override = helperOverride;
    if (override != null) return startHelper(override, cwd, check: check);
    final helperName = _term(
      () => rust_lt.termHelperName(
        windows: Platform.isWindows,
        macos: Platform.isMacOS,
      ),
    );
    final location = File(
      Platform.resolvedExecutable,
    ).parent.uri.resolve(helperName);
    return startHelper(File.fromUri(location), cwd, check: check);
  }

  @visibleForTesting
  static Future<LocalTerminal> startHelper(
    File helper,
    Directory cwd, {
    required void Function() check,
  }) async {
    if (!helper.isAbsolute || !await helper.exists()) {
      throw UnsupportedError('No packaged PTY helper');
    }
    check();
    final p = await Process.start(
      helper.path,
      const [],
      workingDirectory: cwd.path,
      includeParentEnvironment: false,
      environment: shellEnvironment(
        home: cwd.path,
        windows: Platform.isWindows,
        systemRoot: Platform.environment['SystemRoot'],
      ),
    );
    final term = LocalTerminal._(p);
    try {
      check();
      return term;
    } catch (_) {
      await term.close();
      rethrow;
    }
  }

  @override
  void write(String text) {
    final bytes = utf8.encode(text);
    final spans = _term(
      () => rust_lt.termWriteChunks(byteLen: bytes.length.toDouble()),
    );
    if (spans.length.isOdd) throw _TermPlanError('term write chunks');
    var expectAt = 0;
    for (var i = 0; i + 1 < spans.length; i += 2) {
      final at = spans[i], n = spans[i + 1];
      if (at != expectAt || n <= 0 || at + n > bytes.length) {
        throw _TermPlanError('term write span');
      }
      expectAt = at + n;
    }
    if (expectAt != bytes.length) {
      throw _TermPlanError('term write coverage');
    }
    for (var i = 0; i + 1 < spans.length; i += 2) {
      final at = spans[i], n = spans[i + 1];
      _process.stdin.add([
        0,
        0,
        n >> 16,
        (n >> 8) & 255,
        n & 255,
        ...bytes.getRange(at, at + n),
      ]);
    }
  }

  @override
  void resize(int columns, int rows) {
    final plan = _termResize(columns, rows);
    final c = plan[0], r = plan[1];
    _process.stdin.add([1, c >> 8, c & 255, r >> 8, r & 255]);
  }

  @override
  Future<void> close() async {
    unawaited(_process.stdin.close().catchError((Object _) {}));
    await _process.exitCode.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        _process.kill(ProcessSignal.sigkill);
        return _process.exitCode;
      },
    );
  }
}

class VerifiedSshTerminal implements DeviceTerminal {
  VerifiedSshTerminal._(this._client, this._session) {
    _session.stderr.drain<void>().ignore();
  }
  final SSHClient _client;
  final SSHSession _session;
  @override
  Stream<List<int>> get output => _session.stdout.cast<List<int>>();
  static Future<VerifiedSshTerminal> open({
    required String host,
    required int port,
    required String user,
    required String fingerprint,
    required String password,
    required void Function() check,
  }) async {
    final destCode = _term(
      () => rust_lt.termSshDestinationCode(
        host: host,
        hostIsIpv6:
            InternetAddress.tryParse(host)?.type == InternetAddressType.IPv6,
        user: user,
        port: port,
        fingerprint: fingerprint,
      ),
    );
    if (destCode != 0 && destCode != 1) {
      throw _TermPlanError('term ssh dest $destCode');
    }
    final invalidDestination = destCode == 0;
    if (invalidDestination) {
      throw const FormatException(
        'Invalid SSH destination or host fingerprint',
      );
    }
    if (password.isEmpty) throw const FormatException('Missing SSH credential');
    check();
    final socket = await SSHSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 8),
    );
    SSHClient? client;
    try {
      check();
      String? secret = password;
      client = SSHClient(
        socket,
        username: user,
        onPasswordRequest: () {
          check();
          final reply = secret;
          secret = null;
          return reply;
        },
        onVerifyHostKey: (type, bytes) {
          check();
          return ascii.decode(bytes) == fingerprint;
        },
      );
      await client.authenticated.timeout(const Duration(seconds: 10));
      check();
      final s = await client
          .shell(pty: const SSHPtyConfig())
          .timeout(const Duration(seconds: 10));
      check();
      return VerifiedSshTerminal._(client, s);
    } catch (_) {
      client?.close();
      socket.destroy();
      rethrow;
    }
  }

  @override
  void write(String text) =>
      _session.write(Uint8List.fromList(utf8.encode(text)));
  @override
  void resize(int columns, int rows) {
    final plan = _termResize(columns, rows);
    _session.resizeTerminal(plan[0], plan[1]);
  }

  @override
  Future<void> close() async {
    _session.close();
    _client.close();
    await _client.done;
  }
}
