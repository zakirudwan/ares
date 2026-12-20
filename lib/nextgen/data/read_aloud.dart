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
import '../../core/services/becoming_noisy.dart';
import '../../core/services/barge_in_preference.dart' hide BargeInPlanError;
import '../../core/services/client_direct_voice_speaker.dart';
import '../../core/services/hands_free_speech.dart';
import '../../src/rust/api/projects_readaloud.dart' as rust_pr;

final class _RaPlanError extends StateError {
  _RaPlanError(super.message);
}

T _rustPr<T>(T Function() f) {
  try {
    return f();
  } on _RaPlanError {
    rethrow;
  } catch (e) {
    throw _RaPlanError('read_aloud.dart plan failed: $e');
  }
}

class NgReadAloud extends ChangeNotifier {
  NgReadAloud({
    FlutterTts? tts,
    VoiceReplySpeaker? speaker,
    Future<SharedPreferences> Function()? prefs,
    bool? android,
    BargeInMonitor Function()? bargeInMonitor,
    this._becomingNoisy,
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
    if (speakerPlan.length != 3) throw _RaPlanError('speaker plan invalid');
    if (speakerPlan[1] == 1) {
      _ownedDirect = direct as ClientDirectVoiceReplySpeaker;
    }
    _speaker = switch (speakerPlan[0]) {
      1 => speaker,
      2 => direct,
      3 => relaySpeaker,
      _ => null,
    };
    if (speakerPlan[2] == 1) {
      _tts.setCompletionHandler(
        () => _terminal(HandsFreeSpeechOutcome.completed),
      );
      _tts.setCancelHandler(() => _terminal(HandsFreeSpeechOutcome.canceled));
      _tts.setErrorHandler((_) => _terminal(HandsFreeSpeechOutcome.failed));
    }
  }

  late final FlutterTts _tts;
  final BargeInMonitor Function() _bargeInMonitor;
  final Stream<void> Function()? _becomingNoisy;
  final Future<SharedPreferences> Function() _prefs;
  final bool _android;
  late final VoiceReplySpeaker? _speaker;
  ClientDirectVoiceReplySpeaker? _ownedDirect;
  bool _prepared = false;
  bool _disposed = false;
  int _generation = 0;
  int _speakingGeneration = -1;
  String? _readingKey;
  String? _segmentText;
  int _segmentIndex = 0;
  int _segmentCount = 0;
  bool _paused = false;
  Future<void>? _claiming;
  int _stopEpoch = 0;
  // Per-operation transport epoch, as in the speaker/sink: a
  // pause/resume throw landing after a newer transport op
  // intervened must not roll that op's _paused back.
  int _transportEpoch = 0;

  /// The side channels cannot name utterances: a stop's cancel can arrive
  /// after the replacement already speaks. Swallow exactly one such late
  /// cancel; a genuine cancel of the new utterance only comes from a later
  /// stop(), whose generation bump the terminal guard already catches.
  bool _swallowNextCancel = false;

  /// Set by the view to surface playback failures as a toast.
  void Function()? onUnavailable;

  /// The key of the reply currently being read, if any.
  String? get readingKey => _readingKey;
  String? get segmentText => _segmentText;
  int get segmentIndex => _segmentIndex;
  int get segmentCount => _segmentCount;
  bool get paused => _paused;

  /// Pause is offered only while the provider-direct speaker is playing
  /// this read segment by segment: the relay, the device engine and a live
  /// stream cannot hold their position, so they keep Stop alone.
  bool get canPause {
    final speaker = _speaker;
    return _readingKey != null &&
        _segmentCount > 0 &&
        speaker is ClientDirectVoiceReplySpeaker &&
        speaker.supportsPause;
  }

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
    if (startPlan.isNotEmpty && startPlan.first == '-1') {
      // Decline sah teks edge non-ASCII: plain Dart.
      spoken = text.trim();
      if (isParkedAutomotive || spoken.isEmpty || _disposed) return;
    } else if (startPlan.isEmpty) {
      throw _RaPlanError('start plan decline');
    } else {
      if (startPlan.first != '1') return;
      if (startPlan.length < 2) throw _RaPlanError('start plan invalid');
      spoken = startPlan[1];
    }
    final intent = await _claim(key);
    if (intent == null || _disposed) return;
    BargeInMonitor? monitor;
    StreamSubscription<void>? noisySubscription;
    HandsFreeSpeechOutcome? outcome;
    var interrupted = false;
    var ended = false;
    try {
      await _configureVoice();
      if (_disposed || intent != _generation) return;
      // Headset unplug must not reroute this read to the speaker: stop
      // like an interrupt (not a failure). Android only; the receiver
      // exists only while this subscription lives.
      if (_android || _becomingNoisy != null) {
        noisySubscription = (_becomingNoisy ?? becomingNoisyEvents)().listen((
          _,
        ) {
          if (_disposed || intent != _generation) return;
          interrupted = true;
          unawaited(stop());
        }, onError: (Object _) {});
      }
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
                onDead: () {
                  // Mic gave up; playback continues, indicator must not
                  // keep claiming barge-in is listening.
                  if (identical(_liveMonitor, listening)) {
                    _setBargeInMonitor(null);
                  }
                },
              )
              .then(
                (opened) {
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
                      )) ==
                      1) {
                    _setBargeInMonitor(listening);
                  }
                },
                onError: (Object e) {
                  // A monitor failure only kills the monitor. Playback is
                  // still running, so the reading state must stay; clearing
                  // it here showed Read aloud while audio kept playing and
                  // un-paused wake voice over our own TTS.
                  if (identical(_liveMonitor, listening)) {
                    _setBargeInMonitor(null);
                  }
                  // The mic may already be open; do not leave it running
                  // behind a dead indicator until playback ends.
                  unawaited(listening.stop().catchError((Object _) {}));
                },
              ),
        );
      }
      outcome = await _speak(spoken, intent);
    } on _RaPlanError {
      outcome = HandsFreeSpeechOutcome.failed;
      _readingKey = null;
      _clearProgress();
      if (!_disposed) notifyListeners();
      rethrow;
    } catch (_) {
      outcome = HandsFreeSpeechOutcome.failed;
    } finally {
      ended = true;
      // Clear the live-mic claim first: neither the noisy-receiver
      // cancel nor the monitor teardown may gate the indicator (or the
      // reading state cleared below) after playback already ended.
      // The noisy stream is one refcount-shared native subscription
      // (token-fenced natively), so this late cancel cannot
      // unregister a newer read's receiver.
      if (monitor != null && identical(_liveMonitor, monitor)) {
        _setBargeInMonitor(null);
      }
      final noisy = noisySubscription;
      if (noisy != null) {
        unawaited(noisy.cancel().catchError((Object _) {}));
      }
      // Terminal state clears BEFORE the monitor teardown await: during
      // that window canPause must already be false, or a Pause tap
      // latches speaker pause state into the next read.
      if (intent == _generation &&
          !interrupted &&
          outcome != null &&
          !_disposed) {
        _readingKey = null;
        _clearProgress();
        notifyListeners();
      }
      await monitor?.stop();
    }
    // A user interrupt is not a failure: stop() already cleaned the state.
    // A null outcome means the side-channel handlers own the terminal state.
    final intentCurrent = intent == _generation;
    if (intentCurrent && !interrupted && outcome != null && !_disposed) {
      _readingKey = null;
      _clearProgress();
      notifyListeners();
    }
    final finalize = _rustPr(
      () => rust_pr.readAloudFinalizeCode(
        interrupted: interrupted,
        outcomePresent: outcome != null,
        disposed: _disposed,
        intentCurrent: intentCurrent,
        outcome: outcome?.index ?? -1,
      ),
    );
    if (finalize < 0 || finalize > 2) {
      throw _RaPlanError('finalize decline: $finalize');
    }
    if (finalize == 0) return;
    if (finalize == 2) {
      onUnavailable?.call();
    }
  }

  /// Stops playback and clears the reading state. A public stop also
  /// cancels a claim still in flight, so a queued read cannot start
  /// after the user pressed Stop; the claim's own internal stop passes
  /// [internal] and must not cancel itself.
  Future<void> stop({bool internal = false}) async {
    final had = _readingKey;
    if (isParkedAutomotive) return;
    if (!internal && _claiming != null) _stopEpoch++;
    // Plain fence first: clear state before any plan can throw.
    _generation++;
    _transportEpoch++;
    _readingKey = null;
    _clearProgress();
    if (had != null && !_disposed) notifyListeners();
    try {
      final plan = _rustPr(
        () => rust_pr.readAloudStopPlan(
          parked: false,
          hadKey: had != null,
          disposed: _disposed,
          hasSpeaker: _speaker != null,
        ),
      );
      if (plan.length != 4 ||
          plan[0] < 0 ||
          plan[0] > 1 ||
          plan[1] < 0 ||
          plan[1] > 1 ||
          plan[2] < 0 ||
          plan[2] > 2 ||
          plan[3] < 0 ||
          plan[3] > 1) {
        throw _RaPlanError('stop plan invalid');
      }
      if (plan[0] == 0) return;
      if (plan[2] == 1) {
        await _speaker!.stop();
      } else {
        if (plan[3] == 1) _swallowNextCancel = true;
        await _tts.stop();
      }
    } catch (_) {
      // A failed plan/stop must not leave audio running behind a cleared
      // label: fall back to stopping the engine directly, best effort.
      try {
        await (_speaker?.stop() ?? _tts.stop());
      } catch (_) {}
    }
  }

  /// Pauses the current playback without losing the position.
  Future<void> pause() async {
    if (!canPause || _paused) return;
    _paused = true;
    if (!_disposed) notifyListeners();
    final epoch = ++_transportEpoch;
    final generation = _generation;
    try {
      final speaker = _speaker;
      if (speaker is ClientDirectVoiceReplySpeaker) await speaker.pause();
    } catch (_) {
      // Playback never paused: roll the claim back (same read
      // only; a stop/new read already cleared or owns _paused)
      // instead of showing Resume over audible playback.
      if (epoch == _transportEpoch && generation == _generation && _paused) {
        _paused = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  /// Resumes the paused playback.
  Future<void> resume() async {
    if (!_paused) return;
    _paused = false;
    if (!_disposed) notifyListeners();
    final epoch = ++_transportEpoch;
    final generation = _generation;
    try {
      final speaker = _speaker;
      if (speaker is ClientDirectVoiceReplySpeaker) await speaker.resume();
    } catch (_) {
      // Still paused below: roll back (same read only) so the
      // next tap retries resume instead of pausing again.
      if (epoch == _transportEpoch && generation == _generation && !_paused) {
        _paused = true;
        if (!_disposed) notifyListeners();
      }
    }
  }

  void _clearProgress() {
    _paused = false;
    _segmentText = null;
    _segmentIndex = 0;
    _segmentCount = 0;
  }

  /// Serializes the stop/claim section: two quick taps on different replies
  /// cannot interleave, so the second tap always stops what the first
  /// started before claiming its own reply.
  Future<int?> _claim(String key) async {
    final previous = _claiming;
    final epoch = _stopEpoch;
    final done = Completer<void>();
    _claiming = done.future;
    try {
      if (previous != null) await previous;
      await stop(internal: true);
      if (epoch != _stopEpoch) return null;
      if ((_rustPr(() => rust_pr.readAloudClaimCode(disposed: _disposed))) ==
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
            )) ==
            0) {
          return HandsFreeSpeechOutcome.unavailable;
        }
      }
      if (speaker is ClientDirectVoiceReplySpeaker) {
        return speaker.speak(
          text,
          isCurrent: () => !_disposed && intent == _generation,
          onSegment: (segment, index, total) {
            if (_disposed || intent != _generation) return;
            _segmentText = segment;
            _segmentIndex = index;
            _segmentCount = total;
            notifyListeners();
          },
        );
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
        )) ==
        0) {
      return HandsFreeSpeechOutcome.canceled;
    }
    _speakingGeneration = intent;
    final result = await _tts.speak(text);
    if ((_rustPr(
          () => rust_pr.readAloudSpeakResultCode(resultIsOne: result == 1),
        )) ==
        0) {
      return HandsFreeSpeechOutcome.failed;
    }
    return null;
  }

  void _terminal(HandsFreeSpeechOutcome outcome) {
    final code = _rustPr(
      () => rust_pr.readAloudTerminalCode(
        disposed: _disposed,
        hasReadingKey: _readingKey != null,
        speakingCurrent: _speakingGeneration == _generation,
        outcome: outcome.index,
        swallowNextCancel: _swallowNextCancel,
      ),
    );
    if (code == 0) return;
    if (code == 1) {
      _swallowNextCancel = false;
      return;
    }
    _swallowNextCancel = false;
    _generation++;
    _readingKey = null;
    _clearProgress();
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
      final voiceCode = _rustPr(
        () => rust_pr.readAloudVoiceCode(
          namePresent: voiceName != null,
          nameEmpty: voiceName?.isEmpty ?? true,
          nameEqualsLocale: voiceName == voiceLocale,
        ),
      );
      if (voiceCode == 1) {
        await _tts.setLanguage(voiceName!);
      } else if (voiceCode == 2) {
        await _tts.setVoice({'name': voiceName!, 'locale': voiceLocale ?? ''});
      }
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
    } on _RaPlanError {
      rethrow;
    } catch (_) {
      // Keep the engine default voice.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _transportEpoch++;
    _readingKey = null;
    _clearProgress();
    _liveMonitor = null;
    final speaker = _speaker;
    final owned = _ownedDirect;
    _ownedDirect = null;
    Future<void> stopping;
    try {
      stopping = isParkedAutomotive
          ? Future<void>.value()
          : speaker != null
          ? speaker.stop()
          : _tts.stop();
    } catch (_) {
      stopping = Future<void>.value();
    }
    unawaited(
      stopping.catchError((Object _) {}).whenComplete(() => owned?.dispose()),
    );
    super.dispose();
  }
}
