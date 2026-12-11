/// A small RFB (VNC) client for the Bot Desktop viewer.
///
/// The gateway's `/api/display/ws` splices the bot's Xvnc socket into a
/// WebSocket as binary frames (`hermes_cli/web_routers/display.py`). Xvnc runs
/// with `-SecurityTypes None`, so the handshake is version, security type and
/// ClientInit. This client asks for 32-bit true colour and the Raw, CopyRect
/// and DesktopSize encodings only: enough to show the screen and to send the
/// pointer and keyboard the gateway forwards from the lease holder.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../src/rust/api/bot_display_rfb.dart' as rust_rfb;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rfbNativeFailed = false;
void _rfbNoteFailure(Object error) {
  if (_rfbNativeFailed) return;
  _rfbNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _rfbNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _rfbNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _rfbPlan(Object Function() call, int Function() fallback, int max) {
  if (_rfbNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _rfbNoteFailure(e);
    return fallback();
  }
}

/// The byte pipe to one bot's screen.
abstract interface class BotDisplayChannel {
  /// Binary frames from the screen. Done when the pipe closes.
  Stream<List<int>> get incoming;
  void add(List<int> bytes);
  Future<void> close([int code = WebSocketStatus.normalClosure]);

  /// The close code the gateway sent (4000 control taken, 4001 screen gone,
  /// 4401 ticket refused), once closed.
  int? get closeCode;
}

final class WebSocketDisplayChannel implements BotDisplayChannel {
  WebSocketDisplayChannel(this._socket);
  final WebSocket _socket;

  @override
  late final Stream<List<int>> incoming = _socket
      .where((frame) => frame is List<int>)
      .cast<List<int>>();

  @override
  void add(List<int> bytes) {
    if (_socket.readyState == WebSocket.open) _socket.add(bytes);
  }

  @override
  Future<void> close([int code = WebSocketStatus.normalClosure]) async {
    try {
      await _socket.close(code);
    } catch (_) {}
  }

  @override
  int? get closeCode => _socket.closeCode;
}

final class BotDisplayRfbException implements Exception {
  const BotDisplayRfbException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _ByteQueue {
  final _chunks = Queue<Uint8List>();
  int _head = 0;
  int length = 0;

  void add(List<int> data) {
    if (data.isEmpty) return;
    _chunks.add(data is Uint8List ? data : Uint8List.fromList(data));
    length += data.length;
  }

  /// The next [count] bytes, or null until that many have arrived.
  Uint8List? take(int count) {
    if (_rfbPlan(
          () => rust_rfb.rfbQueueTake(count: count, length: length),
          () => count > length ? 0 : 1,
          1,
        ) ==
        0) {
      return null;
    }
    final out = Uint8List(count);
    var filled = 0;
    while (filled < count) {
      final chunk = _chunks.first;
      final available = chunk.length - _head;
      final want = count - filled;
      final step = available < want ? available : want;
      out.setRange(filled, filled + step, chunk, _head);
      filled += step;
      _head += step;
      if (_head == chunk.length) {
        _chunks.removeFirst();
        _head = 0;
      }
    }
    length -= count;
    return out;
  }
}

enum _Phase {
  version,
  security,
  securityResult,
  failureLength,
  failureText,
  serverInit,
  serverName,
  message,
  updateHeader,
  rectHeader,
  rectRaw,
  rectCopy,
  cutTextHeader,
  colourMapHeader,
  skip,
}

class BotDisplayRfb {
  BotDisplayRfb(this._channel, {this.onFrame, this.onClosed}) {
    // A handshake nobody awaited must not surface as an unhandled error.
    ready.ignore();
    _subscription = _channel.incoming.listen(
      _onData,
      onError: (Object _) => _shutdown('The screen connection failed'),
      onDone: () => _shutdown(null),
      cancelOnError: true,
    );
  }

  static const maxDimension = 8192;
  static const maxFramebufferBytes = 96 * 1024 * 1024;
  static const _maxSkip = 1024 * 1024;

  static const keyBackspace = 0xff08;
  static const keyTab = 0xff09;
  static const keyReturn = 0xff0d;
  static const keyEscape = 0xff1b;
  static const keyDelete = 0xffff;

  final BotDisplayChannel _channel;

  /// Called after each complete framebuffer update.
  void Function()? onFrame;

  /// Called once when the stream ends; [error] is null for a plain close.
  void Function(String? error)? onClosed;

  late final StreamSubscription<List<int>> _subscription;
  final _in = _ByteQueue();
  final _ready = Completer<void>();
  var _phase = _Phase.version;
  var _minor = 8;
  int? _securityCount;
  var _pending = 0;
  var _rectsLeft = 0;
  var _rectX = 0;
  var _rectY = 0;
  var _rectW = 0;
  var _rectH = 0;
  var _live = false;
  var _closed = false;
  String? _error;
  int _width = 0;
  int _height = 0;
  Uint8List _framebuffer = Uint8List(0);
  int _frames = 0;
  String _name = '';

  /// Completes once the server's screen size is known and the first frame
  /// has been asked for; fails if the handshake is refused or the pipe closes.
  Future<void> get ready => _ready.future;
  bool get isLive => _live && !_closed;
  bool get isClosed => _closed;
  String? get error => _error;
  int get width => _width;
  int get height => _height;
  int get frames => _frames;
  String get desktopName => _name;
  int? get closeCode => _channel.closeCode;

  /// RGBA, `width * height * 4` bytes, updated in place.
  Uint8List get framebuffer => _framebuffer;

  void _send(List<int> bytes) {
    if (!_closed) _channel.add(bytes);
  }

  void _onData(List<int> data) {
    if (_closed) return;
    _in.add(data);
    try {
      while (!_closed && _advance()) {}
    } on BotDisplayRfbException catch (e) {
      _shutdown(e.message);
    } catch (_) {
      _shutdown('The screen sent data the viewer could not read');
    }
  }

  Never _refuse(String message) => throw BotDisplayRfbException(message);

  /// Consumes one protocol element. False when more bytes are needed.
  bool _advance() {
    switch (_phase) {
      case _Phase.version:
        final raw = _in.take(12);
        if (raw == null) return false;
        final match = RegExp(
          r'^RFB (\d{3})\.(\d{3})\n$',
        ).firstMatch(ascii.decode(raw, allowInvalid: true));
        final majorEq3 = match != null && int.parse(match.group(1)!) == 3;
        final minor = majorEq3 ? int.parse(match.group(2)!) : 0;
        final versionPlan = _rfbPlan(
          () => rust_rfb.rfbVersion(
            matchFound: match != null,
            majorEq3: majorEq3,
            minor: minor,
          ),
          () => match == null || int.parse(match.group(1)!) != 3
              ? 0
              : (minor >= 8 ? 8 : (minor == 7 ? 7 : 3)),
          8,
        );
        if (versionPlan == 0) {
          _refuse('This is not a screen the viewer can read');
        }
        _minor = versionPlan;
        _send(ascii.encode('RFB 003.00$_minor\n'));
        _phase = _Phase.security;
        return true;
      case _Phase.security:
        if (_minor == 3) {
          final raw = _in.take(4);
          if (raw == null) return false;
          final type = ByteData.sublistView(raw).getUint32(0);
          final securityPlan = _rfbPlan(
            () => rust_rfb.rfbSecurityU32(mode: 0, value: type),
            () => type == 0 ? 0 : (type == 1 ? 1 : 2),
            2,
          );
          if (securityPlan == 0) {
            _phase = _Phase.failureLength;
          } else if (securityPlan == 1) {
            _clientInit();
          } else {
            _refuse('The screen asks for a password the viewer cannot give');
          }
          return true;
        }
        if (_securityCount == null) {
          final raw = _in.take(1);
          if (raw == null) return false;
          _securityCount = raw[0];
          if (_rfbPlan(
                () => rust_rfb.rfbSecurityCount(count: raw[0]),
                () => raw[0] == 0 ? 0 : 1,
                1,
              ) ==
              0) {
            _phase = _Phase.failureLength;
          }
          return true;
        }
        final types = _in.take(_securityCount!);
        if (types == null) return false;
        final typesPlan = _rfbPlan(
          () => rust_rfb.rfbSecurityTypes(
            containsNone: types.contains(1),
            minor: _minor,
          ),
          () => !types.contains(1) ? 0 : (_minor >= 8 ? 1 : 2),
          2,
        );
        if (typesPlan == 0) {
          _refuse('The screen asks for a password the viewer cannot give');
        }
        _send(const [1]);
        if (typesPlan == 1) {
          _phase = _Phase.securityResult;
        } else {
          _clientInit();
        }
        return true;
      case _Phase.securityResult:
        final raw = _in.take(4);
        if (raw == null) return false;
        final resultValue = ByteData.sublistView(raw).getUint32(0);
        if (_rfbPlan(
              () => rust_rfb.rfbSecurityU32(mode: 1, value: resultValue),
              () => resultValue == 0 ? 0 : 1,
              1,
            ) ==
            0) {
          _clientInit();
        } else {
          _phase = _Phase.failureLength;
        }
        return true;
      case _Phase.failureLength:
        final raw = _in.take(4);
        if (raw == null) return false;
        _pending = ByteData.sublistView(raw).getUint32(0);
        if (_rfbPlan(
              () => rust_rfb.rfbTextLimit(pending: _pending),
              () => _pending > 4096 ? 0 : 1,
              1,
            ) ==
            0) {
          _refuse('The screen refused the connection');
        }
        _phase = _Phase.failureText;
        return true;
      case _Phase.failureText:
        final raw = _in.take(_pending);
        if (raw == null) return false;
        final reason = utf8.decode(raw, allowMalformed: true).trim();
        _refuse(reason.isEmpty ? 'The screen refused the connection' : reason);
      case _Phase.serverInit:
        final raw = _in.take(24);
        if (raw == null) return false;
        final view = ByteData.sublistView(raw);
        _resize(view.getUint16(0), view.getUint16(2));
        _pending = view.getUint32(20);
        if (_rfbPlan(
              () => rust_rfb.rfbTextLimit(pending: _pending),
              () => _pending > 4096 ? 0 : 1,
              1,
            ) ==
            0) {
          _refuse('The screen sent an invalid name');
        }
        _phase = _Phase.serverName;
        return true;
      case _Phase.serverName:
        final raw = _in.take(_pending);
        if (raw == null) return false;
        _name = utf8.decode(raw, allowMalformed: true);
        // 32 bits per pixel, little-endian, red in the low byte: the bytes
        // arrive as R, G, B, unused, which is the RGBA the canvas takes once
        // the unused byte is made opaque.
        _send(const [
          0, 0, 0, 0, //
          32, 24, 0, 1,
          0, 255, 0, 255, 0, 255,
          0, 8, 16,
          0, 0, 0,
        ]);
        final encodings = ByteData(4 + 3 * 4)
          ..setUint8(0, 2)
          ..setUint16(2, 3)
          ..setInt32(4, 1) // CopyRect
          ..setInt32(8, 0) // Raw
          ..setInt32(12, -223); // DesktopSize
        _send(encodings.buffer.asUint8List());
        _requestUpdate(incremental: false);
        _live = true;
        _phase = _Phase.message;
        if (!_ready.isCompleted) _ready.complete();
        return true;
      case _Phase.message:
        final raw = _in.take(1);
        if (raw == null) return false;
        final messagePlan = _rfbPlan(
          () => rust_rfb.rfbMessage(msgType: raw[0]),
          () => raw[0] <= 3 ? raw[0] : 4,
          4,
        );
        _phase = switch (messagePlan) {
          0 => _Phase.updateHeader,
          1 => _Phase.colourMapHeader,
          2 => _Phase.message, // Bell
          3 => _Phase.cutTextHeader,
          _ => _refuse('The screen sent a message the viewer does not know'),
        };
        return true;
      case _Phase.updateHeader:
        final raw = _in.take(3);
        if (raw == null) return false;
        _rectsLeft = ByteData.sublistView(raw).getUint16(1);
        if (_rfbPlan(
              () => rust_rfb.rfbUpdateHeader(rects: _rectsLeft),
              () => _rectsLeft == 0 ? 0 : 1,
              1,
            ) ==
            0) {
          _finishUpdate();
        } else {
          _phase = _Phase.rectHeader;
        }
        return true;
      case _Phase.rectHeader:
        final raw = _in.take(12);
        if (raw == null) return false;
        final view = ByteData.sublistView(raw);
        _rectX = view.getUint16(0);
        _rectY = view.getUint16(2);
        _rectW = view.getUint16(4);
        _rectH = view.getUint16(6);
        final encoding = view.getInt32(8);
        // checkRect runs before the pending/phase decision for raw and
        // copy, and _pending is stored before the zero check, as before.
        if (encoding == 0 || encoding == 1) _checkRect(_rectX, _rectY);
        final rectPending = encoding == 0 ? _rectW * _rectH * 4 : 0;
        if (encoding == 0) _pending = rectPending;
        final rectPlan = _rfbPlan(
          () => rust_rfb.rfbRect(encoding: encoding, pending: rectPending),
          () => switch (encoding) {
            0 => rectPending == 0 ? 0 : 1,
            1 => 2,
            -223 => 3,
            _ => 4,
          },
          4,
        );
        switch (rectPlan) {
          case 0:
            _rectDone();
          case 1:
            _phase = _Phase.rectRaw;
          case 2:
            _phase = _Phase.rectCopy;
          case 3:
            _resize(_rectW, _rectH);
            _rectDone();
          default:
            _refuse('The screen used an encoding the viewer did not ask for');
        }
        return true;
      case _Phase.rectRaw:
        final raw = _in.take(_pending);
        if (raw == null) return false;
        final row = _rectW * 4;
        for (var y = 0; y < _rectH; y++) {
          final to = ((_rectY + y) * _width + _rectX) * 4;
          _framebuffer.setRange(to, to + row, raw, y * row);
          for (var alpha = to + 3; alpha < to + row; alpha += 4) {
            _framebuffer[alpha] = 255;
          }
        }
        _rectDone();
        return true;
      case _Phase.rectCopy:
        final raw = _in.take(4);
        if (raw == null) return false;
        final view = ByteData.sublistView(raw);
        final fromX = view.getUint16(0);
        final fromY = view.getUint16(2);
        _checkRect(fromX, fromY);
        final row = _rectW * 4;
        final copy = Uint8List(row * _rectH);
        for (var y = 0; y < _rectH; y++) {
          final from = ((fromY + y) * _width + fromX) * 4;
          copy.setRange(y * row, (y + 1) * row, _framebuffer, from);
        }
        for (var y = 0; y < _rectH; y++) {
          final to = ((_rectY + y) * _width + _rectX) * 4;
          _framebuffer.setRange(to, to + row, copy, y * row);
        }
        _rectDone();
        return true;
      case _Phase.cutTextHeader:
        // The bot's clipboard is not copied onto this device.
        final raw = _in.take(7);
        if (raw == null) return false;
        _skip(ByteData.sublistView(raw).getUint32(3));
        return true;
      case _Phase.colourMapHeader:
        final raw = _in.take(5);
        if (raw == null) return false;
        _skip(ByteData.sublistView(raw).getUint16(3) * 6);
        return true;
      case _Phase.skip:
        if (_in.take(_pending) == null) return false;
        _phase = _Phase.message;
        return true;
    }
  }

  void _skip(int count) {
    if (_rfbPlan(
          () => rust_rfb.rfbSkip(count: count),
          () => count > _maxSkip ? 0 : 1,
          1,
        ) ==
        0) {
      _refuse('The screen sent an oversized message');
    }
    _pending = count;
    _phase = _Phase.skip;
  }

  void _clientInit() {
    _send(const [1]); // shared: other viewers stay connected
    _phase = _Phase.serverInit;
  }

  void _resize(int width, int height) {
    final plan = _rfbPlan(
      () => rust_rfb.rfbResize(
        width: width,
        height: height,
        curW: _width,
        curH: _height,
      ),
      () =>
          width < 1 ||
              height < 1 ||
              width > maxDimension ||
              height > maxDimension ||
              width * height * 4 > maxFramebufferBytes
          ? 0
          : (width == _width && height == _height ? 1 : 2),
      2,
    );
    if (plan == 0) {
      _refuse('The screen is a size the viewer cannot show');
    }
    if (plan == 1) return;
    _width = width;
    _height = height;
    _framebuffer = Uint8List(width * height * 4);
  }

  void _checkRect(int x, int y) {
    if (_rfbPlan(
          () => rust_rfb.rfbCheckRect(
            x: x,
            y: y,
            rectW: _rectW,
            rectH: _rectH,
            width: _width,
            height: _height,
          ),
          () => x + _rectW > _width || y + _rectH > _height ? 0 : 1,
          1,
        ) ==
        0) {
      _refuse('The screen sent a region outside itself');
    }
  }

  void _rectDone() {
    _rectsLeft--;
    if (_rfbPlan(
          () => rust_rfb.rfbRectDone(rectsLeft: _rectsLeft),
          () => _rectsLeft > 0 ? 1 : 0,
          1,
        ) ==
        1) {
      _phase = _Phase.rectHeader;
    } else {
      _finishUpdate();
    }
  }

  void _finishUpdate() {
    _frames++;
    _phase = _Phase.message;
    _requestUpdate(incremental: true);
    onFrame?.call();
  }

  void _requestUpdate({required bool incremental}) {
    final request = ByteData(10)
      ..setUint8(0, 3)
      ..setUint8(1, incremental ? 1 : 0)
      ..setUint16(6, _width)
      ..setUint16(8, _height);
    _send(request.buffer.asUint8List());
  }

  /// Moves the pointer to ([x], [y]) on the bot's screen. [buttons] is the
  /// RFB mask: 1 left, 2 middle, 4 right, 8 wheel up, 16 wheel down.
  void pointer(int x, int y, int buttons) {
    if (!isLive) return;
    final event = ByteData(6)
      ..setUint8(0, 5)
      ..setUint8(1, buttons & 0xff)
      ..setUint16(
        2,
        _rfbPlan(
          () => rust_rfb.rfbClamp(value: x, extent: _width),
          () => x.clamp(0, _width - 1).toInt(),
          _width - 1,
        ),
      )
      ..setUint16(
        4,
        _rfbPlan(
          () => rust_rfb.rfbClamp(value: y, extent: _height),
          () => y.clamp(0, _height - 1).toInt(),
          _height - 1,
        ),
      );
    _send(event.buffer.asUint8List());
  }

  void key(int keysym, {required bool down}) {
    if (!isLive) return;
    final event = ByteData(8)
      ..setUint8(0, 4)
      ..setUint8(1, down ? 1 : 0)
      ..setUint32(4, keysym);
    _send(event.buffer.asUint8List());
  }

  void tapKey(int keysym) {
    key(keysym, down: true);
    key(keysym, down: false);
  }

  /// The X11 keysym of one typed character.
  static int keysymFor(int rune) {
    final isReturn = rune == 0x0a || rune == 0x0d;
    final isTab = !isReturn && rune == 0x09;
    final isBackspace = !isReturn && !isTab && rune == 0x08;
    final isEscape = !isReturn && !isTab && !isBackspace && rune == 0x1b;
    final plan = _rfbPlan(
      () => rust_rfb.rfbKeysym(
        isReturn: isReturn,
        isTab: isTab,
        isBackspace: isBackspace,
        isEscape: isEscape,
        runeLt100:
            !isReturn && !isTab && !isBackspace && !isEscape && rune < 0x100,
      ),
      () => switch (rune) {
        0x0a || 0x0d => 0,
        0x09 => 1,
        0x08 => 2,
        0x1b => 3,
        < 0x100 => 4,
        _ => 5,
      },
      5,
    );
    return switch (plan) {
      0 => keyReturn,
      1 => keyTab,
      2 => keyBackspace,
      3 => keyEscape,
      4 => rune,
      _ => 0x01000000 | rune,
    };
  }

  void typeText(String text) {
    for (final rune in text.runes) {
      tapKey(keysymFor(rune));
    }
  }

  void _shutdown(String? error) {
    final mask = _rfbPlan(
      () => rust_rfb.rfbTeardown(
        mode: 0,
        closed: _closed,
        readyCompleted: !_closed && _ready.isCompleted,
      ),
      () => _closed ? 0 : (1 | (!_ready.isCompleted ? 2 : 0) | 4),
      7,
    );
    if (mask & 1 == 0) return;
    _closed = true;
    _error = error;
    unawaited(_subscription.cancel());
    unawaited(_channel.close());
    if (mask & 2 != 0) {
      _ready.completeError(
        BotDisplayRfbException(error ?? 'The screen closed the connection'),
      );
    }
    if (mask & 4 != 0) onClosed?.call(error);
  }

  /// A clean close: the gateway reads it as the viewer window closing.
  Future<void> close() async {
    final mask = _rfbPlan(
      () => rust_rfb.rfbTeardown(
        mode: 1,
        closed: _closed,
        readyCompleted: !_closed && _ready.isCompleted,
      ),
      () => _closed ? 0 : (1 | (!_ready.isCompleted ? 2 : 0)),
      3,
    );
    if (mask & 1 == 0) return;
    _closed = true;
    await _subscription.cancel();
    if (mask & 2 != 0) {
      _ready.completeError(const BotDisplayRfbException('Viewer closed'));
    }
    await _channel.close();
  }
}
