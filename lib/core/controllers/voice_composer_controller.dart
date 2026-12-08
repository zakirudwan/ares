import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/voice_composer_adapter.dart';
import '../../src/rust/api/voice_attachment.dart' as rust_va;
import '../../src/rust/frb_generated.dart' show RustLib;

T? _va<T>(T Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

/// Owns a single dictation session and edits only its controlled replacement
/// range. Recognition callbacks never have access to chat submission.
class VoiceComposerController extends ChangeNotifier {
  static const defaultFinalResultTimeout = Duration(milliseconds: 3000);

  final TextEditingController textController;
  final VoiceComposerAdapter adapter;
  final Duration finalResultTimeout;

  Timer? _elapsedTimer;
  Timer? _finalDeadlineTimer;
  TextEditingValue? _startValue;
  int? _replacementStart;
  int? _replacementEnd;
  bool _needsLeadingSeparator = false;
  bool _needsTrailingSeparator = false;
  bool _available = false;
  bool _listening = false;
  bool _awaitingFinal = false;
  bool _paused = false;
  bool _receivedSpeech = false;
  bool _acceptResults = false;
  bool _stopping = false;
  bool _disposed = false;
  int _generation = 0;
  Future<bool>? _pendingStart;
  Future<void>? _pendingStop;
  Future<void>? _release;

  bool get starting => _pendingStart != null;
  bool get releasing => _release != null;

  Future<void> settle() async {
    await _pendingStart;
    await _pendingStop;
    await _release;
  }

  Duration _elapsed = Duration.zero;
  String? _status;

  VoiceComposerController({
    required this.textController,
    required this.adapter,
    this.finalResultTimeout = defaultFinalResultTimeout,
  });

  bool get available => _available;
  bool get listening => _listening;
  bool get paused => _paused;
  Duration get elapsed => _elapsed;
  String? get status => _status;

  void clearPaused() {
    if ((_va(
              () => rust_va.vcClearPausedCode(
                disposed: _disposed,
                paused: _paused,
              ),
            ) ??
            ((_disposed || !_paused) ? 0 : 1)) ==
        0) {
      return;
    }
    _paused = false;
    _notify();
  }

  Future<bool> initialize({bool requestPermission = false}) async {
    try {
      if ((_va(
                    () => rust_va.vcInitGateCode(
                      requestPermission: requestPermission,
                    ),
                  ) ??
                  (requestPermission ? 1 : 0)) ==
              0 &&
          !await adapter.hasPermission) {
        _available = false;
        _status = null;
        _notify();
        return false;
      }
      _available = await adapter.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
      _status =
          (_va(() => rust_va.vcInitStatusCode(available: _available)) ??
                  (_available ? 0 : 1)) ==
              0
          ? null
          : 'Speech recognition is unavailable';
    } catch (error) {
      _available = false;
      _status = 'Voice setup failed: $error';
    }
    _notify();
    return _available;
  }

  Future<bool> start({String? localeId}) {
    if ((_va(
              () => rust_va.vcStartGateCode(
                disposed: _disposed,
                listening: _listening,
                starting: starting,
              ),
            ) ??
            ((_disposed || _listening || starting) ? 0 : 1)) ==
        0) {
      return Future.value(false);
    }
    final generation = ++_generation;
    if (_paused) {
      _paused = false;
    }
    final flight = _start(generation, localeId);
    _pendingStart = flight;
    _notify();
    return flight.whenComplete(() {
      if (identical(_pendingStart, flight)) {
        _pendingStart = null;
        _notify();
      }
    });
  }

  Future<bool> _start(int generation, String? localeId) async {
    final pendingStop = _pendingStop;
    if (pendingStop != null) {
      try {
        await pendingStop;
      } catch (_) {}
    }
    if ((_va(
              () => rust_va.vcCurrentCode(
                disposed: _disposed,
                generation: generation,
                current: _generation,
              ),
            ) ??
            ((_disposed || generation != _generation) ? 0 : 1)) ==
        0) {
      return false;
    }
    final release = _release;
    if (release != null) {
      try {
        await release;
      } catch (_) {}
    }
    if ((_va(
              () => rust_va.vcCurrentCode(
                disposed: _disposed,
                generation: generation,
                current: _generation,
              ),
            ) ??
            ((_disposed || generation != _generation) ? 0 : 1)) ==
        0) {
      return false;
    }
    if (!_available && !await initialize(requestPermission: true)) return false;
    if ((_va(
              () => rust_va.vcCurrentCode(
                disposed: _disposed,
                generation: generation,
                current: _generation,
              ),
            ) ??
            ((_disposed || generation != _generation) ? 0 : 1)) ==
        0) {
      return false;
    }

    _startValue = textController.value;
    final insertion = _validSelectionOrEnd(_startValue!);
    _configureReplacement(_startValue!, insertion);
    _receivedSpeech = false;
    _paused = false;
    _awaitingFinal = false;
    _acceptResults = true;
    _listening = true;
    _status = 'Listening';
    _startElapsedTimer();
    _notify();

    try {
      await adapter.listen(
        onResult: ({required transcript, required isFinal}) {
          if (_disposed || generation != _generation) return;
          _handleResult(transcript: transcript, isFinal: isFinal);
        },
        localeId: localeId,
      );
      return (_va(
                () => rust_va.vcCurrentCode(
                  disposed: _disposed,
                  generation: generation,
                  current: _generation,
                ),
              ) ??
              ((!_disposed && generation == _generation) ? 1 : 0)) ==
          1;
    } catch (error) {
      if ((_va(
                () => rust_va.vcCurrentCode(
                  disposed: _disposed,
                  generation: generation,
                  current: _generation,
                ),
              ) ??
              ((!_disposed && generation == _generation) ? 1 : 0)) ==
          1) {
        _handleError(error.toString());
      }
      return false;
    }
  }

  Future<void> stop() {
    final code =
        _va(
          () => rust_va.vcStopCode(
            disposed: _disposed,
            listening: _listening,
            starting: starting,
            hasPendingStop: _pendingStop != null,
          ),
        ) ??
        (_disposed
            ? 0
            : !_listening
            ? (starting ? 1 : 0)
            : _pendingStop != null
            ? 2
            : 3);
    if (code == 0) return Future.value();
    if (code == 1) return _revokePendingStart();
    final inFlight = _pendingStop;
    if (code == 2 && inFlight != null) return inFlight;

    final generation = _generation;
    final future = _stopActive(generation);
    _pendingStop = future;
    return future.whenComplete(() {
      if (identical(_pendingStop, future)) {
        _pendingStop = null;
      }
    });
  }

  Future<void> _revokePendingStart() async {
    ++_generation;
    _acceptResults = false;
    _stopping = false;
    _awaitingFinal = false;
    _cancelFinalDeadline();
    _clearSession();
    final pending = _pendingStart;
    final previousRelease = _release;
    final release = _setRelease(
      Future.wait([
        if (previousRelease != null) previousRelease.catchError((Object _) {}),
        adapter.cancel().catchError((Object _) {}),
      ]).then((_) {}),
    );
    await release;
    await pending;
  }

  Future<void> _stopActive(int generation) async {
    _stopping = true;
    _cancelFinalDeadline();
    Object? stopError;
    try {
      await adapter.stop();
    } catch (error) {
      stopError = error;
    } finally {
      final code =
          _va(
            () => rust_va.vcStopFinishCode(
              disposed: _disposed,
              generation: generation,
              current: _generation,
              listening: _listening,
              acceptResults: _acceptResults,
              hasError: stopError != null,
            ),
          ) ??
          ((_disposed || generation != _generation)
              ? 0
              : (_listening || _acceptResults)
              ? 1
              : stopError != null
              ? 2
              : 0);
      if (code != 0) {
        _stopping = false;
        _awaitingFinal = false;
        if (code == 1) {
          _acceptResults = false;
          _finishListening(status: stopError?.toString());
          _clearSession();
        } else if (stopError != null) {
          _status = stopError.toString();
          _notify();
        }
      }
    }
  }

  Future<void> cancel() async {
    if (_disposed) return;
    ++_generation;
    _acceptResults = false;
    _stopping = false;
    _pendingStop = null;
    _awaitingFinal = false;
    _cancelFinalDeadline();
    final snapshot =
        (_va(
                  () => rust_va.vcCancelSnapshotCode(
                    listening: _listening,
                    hasStartValue: _startValue != null,
                  ),
                ) ??
                ((_listening && _startValue != null) ? 1 : 0)) ==
            1
        ? _startValue
        : null;
    _finishListening(status: null);
    if (snapshot != null) textController.value = snapshot;
    _clearSession();
    final previousRelease = _release;
    try {
      final release = _setRelease(
        Future.wait([
          if (previousRelease != null)
            previousRelease.catchError((Object _) {}),
          adapter.cancel(),
        ]).then((_) {}),
      );
      await release;
      await _pendingStart;
    } catch (error) {
      if (!_disposed) {
        _status = error.toString();
        _notify();
      }
    }
  }

  void _handleResult({required String transcript, required bool isFinal}) {
    if ((_va(
              () => rust_va.vcResultGateCode(
                disposed: _disposed,
                acceptResults: _acceptResults,
              ),
            ) ??
            ((_disposed || !_acceptResults) ? 0 : 1)) ==
        0) {
      return;
    }
    final recognized = transcript.trim();
    if (recognized.isEmpty) {
      final emptyCode =
          _va(
            () => rust_va.vcEmptyResultCode(
              disposed: _disposed,
              acceptResults: _acceptResults,
              isFinal: isFinal,
              stopping: _stopping,
            ),
          ) ??
          (!isFinal
              ? 0
              : _stopping
              ? 1
              : 2);
      if (emptyCode != 0) {
        _cancelFinalDeadline();
        if (emptyCode == 1) {
          _acceptResults = false;
          return;
        }
        final generation = _generation;
        final shouldPause = _receivedSpeech;
        _acceptResults = false;
        _finishListening(status: null, paused: shouldPause);
        _clearSession();
        unawaited(_setRelease(_stopAdapterAfterFinal(generation)));
      }
      return;
    }

    _receivedSpeech = true;
    final value = textController.value;
    var start = _replacementStart;
    var end = _replacementEnd;
    if ((_va(
              () => rust_va.vcRangeValidCode(
                hasStart: start != null,
                hasEnd: end != null,
                start: start ?? 0,
                end: end ?? 0,
                textLength: value.text.length,
              ),
            ) ??
            ((start == null ||
                    end == null ||
                    start < 0 ||
                    end < start ||
                    end > value.text.length)
                ? 0
                : 1)) ==
        0) {
      final fallback = _validSelectionOrEnd(value);
      start = fallback.start;
      end = fallback.end;
      _configureReplacement(value, fallback);
    }

    final leading =
        (_va(
                  () => rust_va.vcSeparatorCode(
                    needs: _needsLeadingSeparator,
                    isPunctuation: _isClosingPunctuation(recognized[0]),
                  ),
                ) ??
                ((_needsLeadingSeparator &&
                        !_isClosingPunctuation(recognized[0]))
                    ? 1
                    : 0)) ==
            1
        ? ' '
        : '';
    final trailing =
        (_va(
                  () => rust_va.vcSeparatorCode(
                    needs: _needsTrailingSeparator,
                    isPunctuation: _isOpeningPunctuation(
                      recognized[recognized.length - 1],
                    ),
                  ),
                ) ??
                ((_needsTrailingSeparator &&
                        !_isOpeningPunctuation(
                          recognized[recognized.length - 1],
                        ))
                    ? 1
                    : 0)) ==
            1
        ? ' '
        : '';
    final replacement = '$leading$recognized$trailing';
    final updated = value.text.replaceRange(start!, end!, replacement);
    final caret = start + leading.length + recognized.length;
    textController.value = value.copyWith(
      text: updated,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    );
    _replacementStart = start;
    _replacementEnd = start + replacement.length;
    if (isFinal) {
      _cancelFinalDeadline();
      if ((_va(() => rust_va.vcFinalCode(stopping: _stopping)) ??
              (_stopping ? 1 : 2)) ==
          1) {
        _acceptResults = false;
        _status = 'Dictation ready to edit';
        _notify();
        return;
      }
      final generation = _generation;
      _acceptResults = false;
      _finishListening(status: 'Dictation ready to edit', paused: true);
      _clearSession();
      unawaited(_setRelease(_stopAdapterAfterFinal(generation)));
    } else {
      if ((_va(
                () => rust_va.vcPartialStatusCode(
                  awaitingFinal: _awaitingFinal,
                  stopping: _stopping,
                ),
              ) ??
              ((!_awaitingFinal && !_stopping) ? 1 : 0)) ==
          1) {
        _status = 'Listening';
      }
      _notify();
    }
  }

  Future<void> _stopAdapterAfterFinal(int generation) async {
    try {
      await adapter.stop();
    } catch (error) {
      if (!_disposed && generation == _generation) {
        _paused = false;
        _status = error.toString();
        _notify();
      }
    }
  }

  Future<void> _cancelAdapterAfterDeadline() async {
    try {
      await adapter.cancel();
    } catch (_) {}
  }

  void _handleStatus(String status) {
    final normalized = status.toLowerCase();
    var code = _va(
      () => rust_va.vcStatusCode(
        status: status,
        disposed: _disposed,
        acceptResults: _acceptResults,
        awaitingFinal: _awaitingFinal,
        stopping: _stopping,
        listening: _listening,
      ),
    );
    if (code == null || code < 0) {
      code = _disposed
          ? 0
          : normalized == 'listening'
          ? ((!_acceptResults || _awaitingFinal || _stopping) ? 0 : 1)
          : normalized == 'notlistening'
          ? ((_stopping || !_listening || !_acceptResults || _awaitingFinal)
                ? 0
                : 2)
          : (normalized == 'stopped' || normalized == 'canceled')
          ? ((_stopping || !_listening) ? 0 : 3)
          : normalized == 'done'
          ? ((_stopping || !_listening) ? 0 : 4)
          : 0;
    }
    if (code == 1) {
      _listening = true;
      _status = 'Listening';
      _notify();
      return;
    }
    if (code == 2) {
      _awaitingFinal = true;
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
      _armFinalDeadline(_generation);
      _notify();
      return;
    }
    if (code == 3) {
      _cancelFinalDeadline();
      _acceptResults = false;
      _finishListening(status: null, paused: false);
      _clearSession();
      return;
    }
    if (code == 4) {
      _cancelFinalDeadline();
      final shouldPause = _receivedSpeech;
      _acceptResults = false;
      _finishListening(status: null, paused: shouldPause);
      _clearSession();
    }
  }

  void _handleError(String message) {
    if ((_va(
              () => rust_va.vcErrorCode(
                disposed: _disposed,
                listening: _listening,
                acceptResults: _acceptResults,
              ),
            ) ??
            ((_disposed || (!_listening && !_acceptResults)) ? 0 : 1)) ==
        0) {
      return;
    }
    _cancelFinalDeadline();
    _acceptResults = false;
    _stopping = false;
    _finishListening(status: message, paused: false);
    _clearSession();
  }

  void _armFinalDeadline(int generation) {
    if ((_va(
              () => rust_va.vcDeadlineArmCode(
                hasTimer: _finalDeadlineTimer != null,
                disposed: _disposed,
                generation: generation,
                current: _generation,
              ),
            ) ??
            ((_finalDeadlineTimer != null ||
                    _disposed ||
                    generation != _generation)
                ? 0
                : 1)) ==
        0) {
      return;
    }
    _finalDeadlineTimer = Timer(
      finalResultTimeout,
      () => _onFinalDeadline(generation),
    );
  }

  void _onFinalDeadline(int generation) {
    if ((_va(
              () => rust_va.vcDeadlineFireCode(
                disposed: _disposed,
                generation: generation,
                current: _generation,
                stopping: _stopping,
                listening: _listening,
                awaitingFinal: _awaitingFinal,
              ),
            ) ??
            ((_disposed ||
                    generation != _generation ||
                    _stopping ||
                    !_listening ||
                    !_awaitingFinal)
                ? 0
                : 1)) ==
        0) {
      return;
    }
    _finalDeadlineTimer = null;
    _acceptResults = false;
    _finishListening(status: null, paused: false);
    _clearSession();
    unawaited(_setRelease(_cancelAdapterAfterDeadline()));
  }

  void _cancelFinalDeadline() {
    _finalDeadlineTimer?.cancel();
    _finalDeadlineTimer = null;
  }

  Future<void> _setRelease(Future<void> raw) {
    late final Future<void> tracked;
    tracked = raw.whenComplete(() {
      if (identical(_release, tracked)) {
        _release = null;
        _notify();
      }
    });
    _release = tracked;
    unawaited(tracked.then<void>((_) {}, onError: (Object _) {}));
    _notify();
    return tracked;
  }

  TextSelection _validSelectionOrEnd(TextEditingValue value) {
    final selection = value.selection;
    if ((_va(
              () => rust_va.vcSelectionValidCode(
                isValid: selection.isValid,
                start: selection.start,
                end: selection.end,
                textLength: value.text.length,
              ),
            ) ??
            ((selection.isValid &&
                    selection.start >= 0 &&
                    selection.end >= selection.start &&
                    selection.end <= value.text.length)
                ? 1
                : 0)) ==
        1) {
      return selection;
    }
    return TextSelection.collapsed(offset: value.text.length);
  }

  void _configureReplacement(TextEditingValue value, TextSelection selection) {
    _replacementStart = selection.start;
    _replacementEnd = selection.end;
    final beforeNonEmpty =
        selection.start > 0 &&
        value.text
            .substring(selection.start - 1, selection.start)
            .trim()
            .isNotEmpty;
    final afterNonEmpty =
        selection.end < value.text.length &&
        value.text
            .substring(selection.end, selection.end + 1)
            .trim()
            .isNotEmpty;
    final mask =
        _va(
          () => rust_va.vcConfigureCode(
            start: selection.start,
            end: selection.end,
            textLength: value.text.length,
            beforeNonEmpty: beforeNonEmpty,
            afterNonEmpty: afterNonEmpty,
          ),
        ) ??
        ((beforeNonEmpty ? 1 : 0) | (afterNonEmpty ? 2 : 0));
    _needsLeadingSeparator = mask & 1 != 0;
    _needsTrailingSeparator = mask & 2 != 0;
  }

  bool _isClosingPunctuation(String character) =>
      '.,!?;:)]}'.contains(character);

  bool _isOpeningPunctuation(String character) => '([{'.contains(character);

  void _startElapsedTimer() {
    _elapsedTimer?.cancel();
    _elapsed = Duration.zero;
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if ((_va(
                () => rust_va.vcTickCode(
                  disposed: _disposed,
                  listening: _listening,
                ),
              ) ??
              ((_disposed || !_listening) ? 0 : 1)) ==
          0) {
        return;
      }
      _elapsed += const Duration(seconds: 1);
      _notify();
    });
  }

  void _finishListening({required String? status, bool paused = false}) {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    _elapsed = Duration.zero;
    _listening = false;
    _awaitingFinal = false;
    _paused = paused;
    _status = status;
    _notify();
  }

  void _clearSession() {
    _startValue = null;
    _replacementStart = null;
    _replacementEnd = null;
    _needsLeadingSeparator = false;
    _needsTrailingSeparator = false;
    _receivedSpeech = false;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if ((_va(() => rust_va.vcDisposeCode(disposed: _disposed)) ??
            (_disposed ? 0 : 1)) ==
        0) {
      return;
    }
    _disposed = true;
    ++_generation;
    _acceptResults = false;
    _stopping = false;
    _pendingStop = null;
    _listening = false;
    _awaitingFinal = false;
    _paused = false;
    _receivedSpeech = false;
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    _cancelFinalDeadline();
    _elapsed = Duration.zero;
    adapter.dispose();
    super.dispose();
  }
}
