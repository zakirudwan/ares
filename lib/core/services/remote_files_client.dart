import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import 'connection_manager.dart';
import 'desktop_gateway_client.dart';

/// In-memory budget for previews (images, PDFs, video) of chat deliveries
/// and Assets. Larger files go to disk instead; see [maxLargeAttachmentBytes].
const maxAttachmentDownloadBytes = 25 * 1024 * 1024;

/// Save/Share budget for a gateway file streamed to the phone's cache.
/// Stock Hermes' `/api/fs/download` has no size cap, so 1 GiB is ours.
const maxLargeAttachmentBytes = 1024 * 1024 * 1024;

/// A data source that can write a gateway file straight to disk.
abstract class RemoteFileStreamingSource {
  /// Streams [path] into [target]; returns the server's filename, or null
  /// when this source can't stream that path. Public https URLs stream
  /// under the pinned redirect/private-host rules.
  Future<String?> downloadToFile(
    String path,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  });
}

class RemoteDirectory {
  final String path;
  final String? branch;

  const RemoteDirectory({required this.path, this.branch});
}

class RemoteFileEntry {
  final String name;
  final String path;
  final bool isDirectory;

  const RemoteFileEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
  });

  factory RemoteFileEntry.fromJson(Map<String, dynamic> json) =>
      RemoteFileEntry(
        name: json['name'] as String? ?? '',
        path: json['path'] as String? ?? '',
        isDirectory: json['isDirectory'] == true,
      );
}

class RemoteTextPreview {
  final String path;
  final String text;
  final String language;
  final String mimeType;
  final int byteSize;
  final bool binary;
  final bool truncated;

  const RemoteTextPreview({
    required this.path,
    required this.text,
    required this.language,
    required this.mimeType,
    required this.byteSize,
    required this.binary,
    required this.truncated,
  });

  factory RemoteTextPreview.fromJson(Map<String, dynamic> json) =>
      RemoteTextPreview(
        path: json['path'] as String? ?? '',
        text: json['text'] as String? ?? '',
        language: json['language'] as String? ?? 'text',
        mimeType: json['mimeType'] as String? ?? 'text/plain',
        byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
        binary: json['binary'] == true,
        truncated: json['truncated'] == true,
      );
}

class RemoteFileDownload {
  final String filename;
  final Uint8List bytes;

  RemoteFileDownload({required this.filename, required List<int> bytes})
    : bytes = Uint8List.fromList(bytes);
}

abstract class RemoteFilesDataSource {
  Future<RemoteDirectory> defaultDirectory();
  Future<List<RemoteFileEntry>> listDirectory(String path);
  Future<RemoteTextPreview> readText(String path);
  Future<RemoteFileDownload> download(String path);
}

class RemoteFilesClient
    implements RemoteFilesDataSource, RemoteFileStreamingSource {
  final DashboardClient dashboard;
  final String? profile;
  final String? sessionId;
  final int? maxDownloadBytes;
  http.Client? _urlHttpClient;
  bool _closed = false;

  RemoteFilesClient({
    required this.dashboard,
    this.profile,
    this.sessionId,
    this.maxDownloadBytes,
    this._urlHttpClient,
  });

  factory RemoteFilesClient.fromConnection(
    SavedConnection connection, {
    String? sessionId,
    http.Client? httpClient,
    http.Client? urlHttpClient,
    int? maxDownloadBytes,
  }) {
    final baseUri = Uri.parse(
      DesktopGatewayClient.normalizedGatewayBaseUrl(connection),
    );
    return RemoteFilesClient(
      dashboard: DashboardClient(
        host: baseUri.host,
        port: baseUri.port,
        useHttps: baseUri.scheme == 'https',
        pathPrefix: baseUri.path == '/' ? '' : baseUri.path,
        proxied: connection.dashboardProxied,
        username: connection.dashboardUsername,
        password: connection.dashboardPassword,
        gatewayProfile: connection.gatewayProfile,
        clientCertificate: connection.clientCertificate,
        deploymentToken: connection.deploymentToken,
        customHeaders: connection.customHeaders,
        httpClient: httpClient,
      ),
      profile: connection.gatewayProfile,
      sessionId: sessionId,
      maxDownloadBytes: maxDownloadBytes,
      urlHttpClient: urlHttpClient,
    );
  }

  Map<String, String> _scopedQuery(
    Map<String, String> parameters, {
    bool includeSession = false,
  }) => {
    ...parameters,
    if (profile?.isNotEmpty == true) 'profile': profile!,
    if (includeSession && sessionId?.isNotEmpty == true)
      'session_id': sessionId!,
  };

  @override
  Future<RemoteDirectory> defaultDirectory() async {
    final data = await dashboard.apiGet(
      'fs/default-cwd',
      queryParameters: _scopedQuery(const {}),
    );
    return RemoteDirectory(
      path: data['cwd'] as String? ?? '/',
      branch: data['branch'] as String?,
    );
  }

  @override
  Future<List<RemoteFileEntry>> listDirectory(String path) async {
    final data = await dashboard.apiGet(
      'fs/list',
      queryParameters: _scopedQuery({'path': path}),
    );
    final error = data['error'] as String?;
    if (error != null && error.isNotEmpty) {
      throw Exception('Could not read directory: $error');
    }
    final entries = (data['entries'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RemoteFileEntry.fromJson)
        .toList();
    entries.sort(
      (left, right) => left.isDirectory == right.isDirectory
          ? left.name.toLowerCase().compareTo(right.name.toLowerCase())
          : left.isDirectory
          ? -1
          : 1,
    );
    return entries;
  }

  @override
  Future<RemoteTextPreview> readText(String path) async {
    final data = await dashboard.apiGet(
      'fs/read-text',
      queryParameters: _scopedQuery({'path': path}),
    );
    return RemoteTextPreview.fromJson(data);
  }

  /// Fail-closed: without an explicit [maxDownloadBytes] budget the
  /// in-memory download is capped at the preview budget. Callers that
  /// need more must opt in explicitly (or stream to disk, 1 GiB).
  @override
  Future<RemoteFileDownload> download(String path) =>
      _download(path, maxDownloadBytes ?? maxAttachmentDownloadBytes);

  /// A browser owns this client; previewing must not close it or inherit an
  /// unbounded Save budget. Enforce the preview limit on the HTTP stream.
  Future<RemoteFileDownload> downloadPreview(String path) => _download(
    path,
    maxDownloadBytes != null && maxDownloadBytes! < maxAttachmentDownloadBytes
        ? maxDownloadBytes
        : maxAttachmentDownloadBytes,
  );

  Future<RemoteFileDownload> _download(String path, int? maxBytes) async {
    if (_closed) throw StateError('Remote files client is closed');
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(path)) {
      return _downloadUrl(Uri.parse(path), maxBytes: maxBytes);
    }
    final response = await dashboard.apiGetBytes(
      'fs/download',
      queryParameters: _scopedQuery({'path': path}, includeSession: true),
      maxBytes: maxBytes,
    );
    final disposition = response.headers['content-disposition'] ?? '';
    final match = RegExp(
      r'''filename\*?=(?:UTF-8''|["'])?([^"';]+)''',
      caseSensitive: false,
    ).firstMatch(disposition);
    return RemoteFileDownload(
      filename: match?.group(1)?.trim() ?? path.split('/').last,
      bytes: response.bodyBytes,
    );
  }

  @override
  Future<String?> downloadToFile(
    String path,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_closed) throw StateError('Remote files client is closed');
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(path)) {
      return _downloadUrlToFile(
        Uri.parse(path),
        target,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    }
    final headers = await dashboard.apiDownloadToFile(
      'fs/download',
      target,
      queryParameters: _scopedQuery({'path': path}, includeSession: true),
      maxBytes: maxLargeAttachmentBytes,
      onProgress: onProgress,
      isCancelled: () => _closed || (isCancelled?.call() ?? false),
    );
    return _dispositionFilename(headers) ?? path.split('/').last;
  }

  static String? _dispositionFilename(Map<String, String> headers) {
    final disposition = headers['content-disposition'] ?? '';
    final match = RegExp(
      r'''filename\*?=(?:UTF-8''|["'])?([^"';]+)''',
      caseSensitive: false,
    ).firstMatch(disposition);
    final name = match?.group(1)?.trim();
    if (name == null || name.isEmpty) return null;
    try {
      return Uri.decodeComponent(name);
    } on ArgumentError {
      return name;
    }
  }

  /// URL-only image-generation results are not filesystem paths. Fetch them
  /// only after an explicit tap, on a separate client with no dashboard auth,
  /// cookies or client certificate. Validate every redirect before sending it.
  ///
  /// Redirect pin (shared by in-memory and stream-to-disk): follow only
  /// 301/302/303/307/308 with a non-empty Location, at most 3 follows
  /// (4 requests), success only on 200. Every hop must stay https with a
  /// non-empty host, no userinfo, and no literal private/loopback/
  /// link-local host. Other 3xx (300/304/305/306) are never followed.
  Future<http.StreamedResponse> _openPublicUrl(
    Uri initial, {
    bool Function()? isCancelled,
  }) async {
    final client = _urlHttpClient ??= _pinnedPublicClient();
    var uri = initial;
    for (var redirects = 0; redirects <= 3; redirects++) {
      if (_closed || (isCancelled?.call() ?? false)) {
        throw StateError('Remote files client is closed');
      }
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          (uri.hasPort && uri.port != 443) ||
          _isPrivateHost(uri.host)) {
        throw const FormatException(
          'Attachment URLs must use HTTPS without credentials',
        );
      }
      final request = http.Request('GET', uri)..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(ApiClient.requestTimeout);
      if (_closed || (isCancelled?.call() ?? false)) {
        await response.stream.listen((_) {}).cancel();
        throw StateError('Remote files client is closed');
      }
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        await response.stream.listen((_) {}).cancel();
        final location = response.headers['location']?.trim();
        if (location == null || location.isEmpty || redirects == 3) {
          throw const FormatException(
            'Attachment redirect limit exceeded or missing destination',
          );
        }
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.listen((_) {}).cancel();
        throw http.ClientException(
          'Attachment download failed: HTTP ${response.statusCode}',
        );
      }
      return response;
    }
    throw const FormatException('Attachment redirect limit exceeded');
  }

  /// Public-URL client with DNS pinned to validated addresses: every
  /// resolved address must be public, and the socket connects to a
  /// validated address while TLS SNI/cert still use the original host.
  /// Injected test clients bypass this (they never open sockets).
  static http.Client _pinnedPublicClient() {
    final inner = HttpClient()
      ..findProxy = (_) => 'DIRECT'
        ..idleTimeout = Duration.zero
        ..autoUncompress = false
        ..connectionFactory = (uri, proxyHost, proxyPort) async {
          if (proxyHost != null || proxyPort != null || uri.scheme != 'https') {
            throw const SocketException('public download refuses proxies');
          }
          final addresses = await InternetAddress.lookup(uri.host);
          if (addresses.isEmpty ||
              addresses.any((address) => _isPrivateAddress(address))) {
            throw const SocketException('private address refused');
          }
          final task = await Socket.startConnect(
            addresses.first,
            uri.hasPort ? uri.port : 443,
          );
          Socket? raw;
          var cancelled = false;
          // HttpClient does not upgrade factory sockets: secure explicitly
          // with the original host for SNI + hostname verification.
          final secure = task.socket.then<Socket>((socket) async {
            raw = socket;
            if (cancelled) {
              socket.destroy();
              throw const SocketException('cancelled');
            }
            try {
              return await SecureSocket.secure(socket, host: uri.host);
            } catch (_) {
              socket.destroy();
              rethrow;
            }
          });
          return ConnectionTask.fromSocket(secure, () {
            cancelled = true;
            raw?.destroy();
            task.cancel();
          });
        };
    return IOClient(inner);
  }

  static bool _isPrivateAddress(InternetAddress address) {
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
          (bytes[0] == 203 && bytes[1] == 0 && bytes[2] == 113);
    }
    if (bytes.length == 16) {
      bool embeddedPrivate(int offset) => _isPrivateAddress(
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
        (bytes[0] == 0x20 && bytes[1] == 0x02);
  }

  static bool _isPrivateHost(String host) {
    var lower = host.toLowerCase();
    if (lower.endsWith('.')) lower = lower.substring(0, lower.length - 1);
    if (lower == 'localhost' ||
        lower.endsWith('.localhost') ||
        lower.endsWith('.local') ||
        lower.endsWith('.internal')) {
      return true;
    }
    // Numeric-only host forms (2130706433, 0x7f000001, 127.1) resolve
    // platform-dependently; refuse them outright.
    if (RegExp(r'^[0-9.]+$').hasMatch(lower) ||
        RegExp(r'^0x[0-9a-f]+$').hasMatch(lower)) {
      final parsed = InternetAddress.tryParse(lower);
      return parsed == null || _isPrivateAddress(parsed);
    }
    final address = InternetAddress.tryParse(host);
    if (address == null) {
      // Zone-id / malformed IP literal: fail closed, not a DNS name.
      return host.contains(':') || host.contains('%');
    }
    return _isPrivateAddress(address);
  }

  static String _urlFilename(Uri initial) =>
      initial.pathSegments.where((segment) => segment.isNotEmpty).lastOrNull ??
      'attachment';

  Future<RemoteFileDownload> _downloadUrl(Uri initial, {int? maxBytes}) async {
    final limit = maxBytes ?? maxDownloadBytes ?? maxAttachmentDownloadBytes;
    if (limit <= 0) throw ArgumentError.value(limit, 'maxDownloadBytes');
    final response = await _openPublicUrl(initial);
    if ((response.contentLength ?? 0) > limit) {
      await response.stream.listen((_) {}).cancel();
      throw const DownloadSizeLimitException();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      ApiClient.requestTimeout,
    )) {
      if (_closed) throw StateError('Remote files client is closed');
      if (bytes.length + chunk.length > limit) {
        throw const DownloadSizeLimitException();
      }
      bytes.add(chunk);
    }
    return RemoteFileDownload(
      filename: _urlFilename(initial),
      bytes: bytes.takeBytes(),
    );
  }

  /// Public URL streamed straight to disk under the same 1 GiB budget as
  /// gateway files. The sink opens only after the final 200 and its
  /// advertised length pass; partial files are deleted on any failure.
  Future<String> _downloadUrlToFile(
    Uri initial,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final response = await _openPublicUrl(initial, isCancelled: isCancelled);
    final total = response.contentLength;
    if ((total ?? 0) > maxLargeAttachmentBytes) {
      await response.stream.listen((_) {}).cancel();
      throw const DownloadSizeLimitException();
    }
    final sink = target.openWrite();
    var received = 0;
    var sinceFlush = 0;
    var complete = false;
    try {
      await for (final chunk in response.stream.timeout(
        ApiClient.requestTimeout,
      )) {
        if (_closed || (isCancelled?.call() ?? false)) {
          throw StateError('Download cancelled');
        }
        received += chunk.length;
        sinceFlush += chunk.length;
        if (received > maxLargeAttachmentBytes) {
          throw const DownloadSizeLimitException();
        }
        sink.add(chunk);
        if (sinceFlush >= 8 * 1024 * 1024) {
          await sink.flush();
          sinceFlush = 0;
        }
        onProgress?.call(received, total);
      }
      if (total != null && received != total) {
        throw const FormatException('Attachment download truncated');
      }
      await sink.flush();
      complete = true;
    } finally {
      Object? closeError;
      try {
        await sink.close();
      } catch (error) {
        closeError = error;
        complete = false;
      }
      if (!complete) {
        try {
          if (await target.exists()) await target.delete();
        } catch (_) {}
      }
      if (closeError != null) throw closeError;
    }
    return _urlFilename(initial);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _urlHttpClient?.close();
    dashboard.close();
  }
}
