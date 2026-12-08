// Read-aloud playback for the NextGen transcript (#288).
//
// Classic offers Read aloud on every assistant reply; NextGen had no TTS at
// all. This controller owns one engine per chat view: starting a reply stops
// whichever reply was being read, and the reading reply's action row shows
// Stop. Voice selection mirrors Classic (`voice_name`/`voice_locale` prefs,
// rate 0.48). Android playback uses the same completion-correlated speaker
// as Classic hands-free, so long replies are chunked to the engine's input
// limit and Stop is a real playback barrier; other platforms use the
// engine's completion/cancel side channels, guarded by generation so a
// stop's late cancel cannot clear the reply that replaced it.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/parked_automotive.dart';
import '../../core/controllers/hands_free_conversation_controller.dart'
    show HandsFreeSpeechOutcome;
import '../../core/services/barge_in_monitor.dart';
import '../../core/services/barge_in_preference.dart';
import '../../core/services/client_direct_voice_speaker.dart';
import '../../core/services/hands_free_speech.dart';
import '../../src/rust/api/projects_readaloud.dart' as rust_pr;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustPrInitStarted = false;
void _rustPrFallbackInit() {
  if (_rustPrInitStarted) return;
  _rustPrInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustPr<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustPrFallbackInit();
    return null;
  }
}

class NgReadAloud extends ChangeNotifier {
  NgReadAloud({
    FlutterTts? tts,
    VoiceReplySpeaker? speaker,
    Future<SharedPreferences> Function()? prefs,
    bool? android,
    BargeInMonitor Function()? bargeInMonitor,
    VoiceReplySpeaker? Function(VoiceReplySpeaker fallback)?
    directSpeakerFactory,
  }) : _bargeInMonitor = bargeInMonitor ?? SpeechToTextBargeInMonitor.new,
       _prefs = prefs ?? SharedPreferences.getInstance,
       _android =
           android ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (isParkedAutomotive) {
      _speaker = null;
      return;
    }
    _tts = tts ?? FlutterTts();
    final relaySpeaker = FlutterVoiceReplySpeaker(_tts);
    final direct = speaker == null && directSpeakerFactory != null
        ? directSpeakerFactory(relaySpeaker)
        : null;
    // A client-direct speaker made here is this controller's to release.
    final speakerPlan = _rustPr(
      () => rust_pr.readAloudSpeakerPlan(
        parked: false,
        hasSpeaker: speaker != null,
        hasFactory: directSpeakerFactory != null,
        directPresent: direct != null,
        directOwned: direct is ClientDirectVoiceReplySpeaker,
        android: _android,
      ),
    );
    if (speakerPlan != null && speakerPlan.length == 3) {
      if (speakerPlan[1] == 1) {
        _ownedDirect = direct as ClientDirectVoiceReplySpeaker;
      }
      _speaker = switch (speakerPlan[0]) {
        1 => speaker,
        2 => direct,
        3 => relaySpeaker,
        _ => null,
      };
    } else {
      if (direct is ClientDirectVoiceReplySpeaker) _ownedDirect = direct;
      _speaker =
          speaker ??
          (directSpeakerFactory != null
              ? direct
              : _android
              ? relaySpeaker
              : null);
    }
    if ((speakerPlan != null && speakerPlan.length == 3
        ? speakerPlan[2] == 1
        : _speaker == null || identical(_speaker, relaySpeaker))) {
      _tts.setCompletionHandler(
        () => _terminal(HandsFreeSpeechOutcome.completed),
      );
      _tts.setCancelHandler(() => _terminal(HandsFreeSpeechOutcome.canceled));
      _tts.setErrorHandler((_) => _terminal(HandsFreeSpeechOutcome.failed));
    }
  }

  late final FlutterTts _tts;
  final BargeInMonitor Function() _bargeInMonitor;
  final Future<SharedPreferences> Function() _prefs;
  final bool _android;
  late final VoiceReplySpeaker? _speaker;
  ClientDirectVoiceReplySpeaker? _ownedDirect;
  bool _prepared = false;
  bool _disposed = false;
  int _generation = 0;
  int _speakingGeneration = -1;
  String? _readingKey;
  Future<void>? _claiming;

  /// The side channels cannot name utterances: a stop's cancel can arrive
  /// after the replacement already speaks. Swallow exactly one such late
  /// cancel; a genuine cancel of the new utterance only comes from a later
  /// stop(), whose generation bump the terminal guard already catches.
  bool _swallowNextCancel = false;

  /// Set by the view to surface playback failures as a toast.
  void Function()? onUnavailable;

  /// The key of the reply currently being read, if any.
  String? get readingKey => _readingKey;

  /// The barge-in monitor whose microphone is open for the current read.
  BargeInMonitor? _liveMonitor;

  /// True while barge-in listens over a read: the microphone is on, and the
  /// view shows that it is.
  bool get bargeInListening => _liveMonitor != null;

  void _setBargeInMonitor(BargeInMonitor? monitor) {
    if (identical(_liveMonitor, monitor)) return;
    _liveMonitor = monitor;
    if (!_disposed) notifyListeners();
  }

  bool isReading(String key) => _readingKey == key;

  /// Reads [text] for the reply identified by [key], stopping any other
  /// reply first. Empty text is a no-op.
  Future<void> read(String key, String text) async {
    final startPlan = _rustPr(
      () => rust_pr.readAloudStartPlan(
        parked: isParkedAutomotive,
        disposed: _disposed,
        text: text,
      ),
    );
    final String spoken;
    if (startPlan != null && startPlan.isNotEmpty && startPlan.first != '-1') {
      if (startPlan.first != '1') return;
      spoken = startPlan[1];
    } else {
      spoken = text.trim();
      if (isParkedAutomotive || spoken.isEmpty || _disposed) return;
    }
    final intent = await _claim(key);
    if (intent == null || _disposed) return;
    BargeInMonitor? monitor;
    HandsFreeSpeechOutcome? outcome;
    var interrupted = false;
    var ended = false;
    try {
      await _configureVoice();
      if (_disposed || intent != _generation) return;
      if (bargeInEnabled.value) {
        final listening = monitor = _bargeInMonitor();
        unawaited(
          listening
              .start(
                onInterrupt: () {
                  interrupted = true;
                  unawaited(stop());
                },
                echoText: spoken,
                isCurrent: () => !_disposed && intent == _generation,
              )
              .then((opened) {
                // The mic is live only once the monitor really opened it,
                // and only while this read is still the one playing.
                if ((_rustPr(
                          () => rust_pr.readAloudMonitorLiveCode(
                            opened: opened,
                            ended: ended,
                            interrupted: interrupted,
                            disposed: _disposed,
                            intentCurrent: intent == _generation,
                          ),
                        ) ??
                        (opened &&
                                !ended &&
                                !interrupted &&
                                !_disposed &&
                                intent == _generation
                            ? 1
                            : 0)) ==
                    1) {
                  _setBargeInMonitor(listening);
                }
              }, onError: (Object _) {}),
        );
      }
      outcome = await _speak(spoken, intent);
    } catch (_) {
      outcome = HandsFreeSpeechOutcome.failed;
    } finally {
      ended = true;
      await monitor?.stop();
      if (monitor != null && identical(_liveMonitor, monitor)) {
        _setBargeInMonitor(null);
      }
    }
    // A user interrupt is not a failure: stop() already cleaned the state.
    // A null outcome means the side-channel handlers own the terminal state.
    final finalize =
        _rustPr(
          () => rust_pr.readAloudFinalizeCode(
            interrupted: interrupted,
            outcomePresent: outcome != null,
            disposed: _disposed,
            intentCurrent: intent == _generation,
            outcome: outcome?.index ?? -1,
          ),
        ) ??
        (interrupted || outcome == null || _disposed || intent != _generation
            ? 0
            : outcome != HandsFreeSpeechOutcome.completed &&
                  outcome != HandsFreeSpeechOutcome.canceled
            ? 2
            : 1);
    if (finalize == 0) return;
    _readingKey = null;
    notifyListeners();
    if (finalize == 2) {
      onUnavailable?.call();
    }
  }

  /// Stops playback and clears the reading state.
  Future<void> stop() async {
    final had = _readingKey;
    final plan = _rustPr(
      () => rust_pr.readAloudStopPlan(
        parked: isParkedAutomotive,
        hadKey: had != null,
        disposed: _disposed,
        hasSpeaker: _speaker != null,
      ),
    );
    if (plan != null && plan.length == 4) {
      if (plan[0] == 0) return;
      _generation++;
      _readingKey = null;
      if (plan[1] == 1) notifyListeners();
      try {
        if (plan[2] == 1) {
          await _speaker!.stop();
        } else {
          if (plan[3] == 1) _swallowNextCancel = true;
          await _tts.stop();
        }
      } catch (_) {
        // A failed stop must not block the next read.
      }
      return;
    }
    if (isParkedAutomotive) return;
    _generation++;
    _readingKey = null;
    if (had != null && !_disposed) notifyListeners();
    try {
      final speaker = _speaker;
      if (speaker != null) {
        await speaker.stop();
      } else {
        if (had != null) _swallowNextCancel = true;
        await _tts.stop();
      }
    } catch (_) {
      // A failed stop must not block the next read.
    }
  }

  /// Serializes the stop/claim section: two quick taps on different replies
  /// cannot interleave, so the second tap always stops what the first
  /// started before claiming its own reply.
  Future<int?> _claim(String key) async {
    final previous = _claiming;
    final done = Completer<void>();
    _claiming = done.future;
    try {
      if (previous != null) await previous;
      await stop();
      if ((_rustPr(() => rust_pr.readAloudClaimCode(disposed: _disposed)) ??
              (_disposed ? 0 : 1)) ==
          0) {
        return null;
      }
      final intent = ++_generation;
      _readingKey = key;
      notifyListeners();
      return intent;
    } finally {
      done.complete();
      if (identical(_claiming, done.future)) _claiming = null;
    }
  }

  Future<HandsFreeSpeechOutcome?> _speak(String text, int intent) async {
    final speaker = _speaker;
    if (speaker != null) {
      if (!_prepared) {
        _prepared = await speaker.prepare();
        if ((_rustPr(
                  () => rust_pr.readAloudPreparedCode(prepared: _prepared),
                ) ??
                (_prepared ? 1 : 0)) ==
            0) {
          return HandsFreeSpeechOutcome.unavailable;
        }
      }
      return speaker.speak(
        text,
        isCurrent: () => !_disposed && intent == _generation,
      );
    }
    await _tts.stop();
    if ((_rustPr(
              () => rust_pr.readAloudSpeakGateCode(
                disposed: _disposed,
                intentCurrent: intent == _generation,
              ),
            ) ??
            (!_disposed && intent == _generation ? 1 : 0)) ==
        0) {
      return HandsFreeSpeechOutcome.canceled;
    }
    _speakingGeneration = intent;
    final result = await _tts.speak(text);
    if ((_rustPr(
              () => rust_pr.readAloudSpeakResultCode(resultIsOne: result == 1),
            ) ??
            (result == 1 ? 1 : 0)) ==
        0) {
      return HandsFreeSpeechOutcome.failed;
    }
    return null;
  }

  void _terminal(HandsFreeSpeechOutcome outcome) {
    final code =
        _rustPr(
          () => rust_pr.readAloudTerminalCode(
            disposed: _disposed,
            hasReadingKey: _readingKey != null,
            speakingCurrent: _speakingGeneration == _generation,
            outcome: outcome.index,
            swallowNextCancel: _swallowNextCancel,
          ),
        ) ??
        (_disposed || _readingKey == null || _speakingGeneration != _generation
            ? 0
            : outcome == HandsFreeSpeechOutcome.canceled && _swallowNextCancel
            ? 1
            : outcome == HandsFreeSpeechOutcome.failed
            ? 3
            : 2);
    if (code == 0) return;
    if (code == 1) {
      _swallowNextCancel = false;
      return;
    }
    _swallowNextCancel = false;
    _generation++;
    _readingKey = null;
    notifyListeners();
    if (code == 3) onUnavailable?.call();
  }

  /// Applies Classic's selected reply voice; best effort, so a missing voice
  /// degrades to the engine default instead of blocking read aloud.
  Future<void> _configureVoice() async {
    try {
      final prefs = await _prefs();
      final voiceName = prefs.getString('voice_name');
      final voiceLocale = prefs.getString('voice_locale');
      final voiceCode =
          _rustPr(
            () => rust_pr.readAloudVoiceCode(
              namePresent: voiceName != null,
              nameEmpty: voiceName?.isEmpty ?? true,
              nameEqualsLocale: voiceName == voiceLocale,
            ),
          ) ??
          (voiceName == null || voiceName.isEmpty
              ? 0
              : voiceName == voiceLocale
              ? 1
              : 2);
      if (voiceCode == 1) {
        await _tts.setLanguage(voiceName!);
      } else if (voiceCode == 2) {
        await _tts.setVoice({'name': voiceName!, 'locale': voiceLocale ?? ''});
      }
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
    } catch (_) {
      // Keep the engine default voice.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _readingKey = null;
    _liveMonitor = null;
    final speaker = _speaker;
    final owned = _ownedDirect;
    _ownedDirect = null;
    final disposeCode =
        _rustPr(
          () => rust_pr.readAloudDisposeCode(
            parked: isParkedAutomotive,
            hasSpeaker: speaker != null,
          ),
        ) ??
        (isParkedAutomotive
            ? 0
            : speaker != null
            ? 1
            : 2);
    final stopping = disposeCode == 0
        ? Future<void>.value()
        : disposeCode == 1
        ? speaker!.stop()
        : _tts.stop();
    unawaited(
      stopping.catchError((Object _) {}).whenComplete(() => owned?.dispose()),
    );
    super.dispose();
  }
}
