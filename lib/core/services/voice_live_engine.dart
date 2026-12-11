import 'dart:async';

import 'package:flutter/foundation.dart';

import '../l10n/service_strings.dart';
import '../parked_automotive.dart';
import '../utils/speech_text.dart';
import '../utils/voice_stop_word.dart';
import 'connection_mutation_barrier.dart';
import 'gpt_live_conversation.dart';
import '../../src/rust/api/voice_live_engine.dart' as rust_vle;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _vleNativeFailed = false;
void _vleNoteFailure(Object error) {
  if (_vleNativeFailed) return;
  _vleNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _vleNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _vleNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _vlePlan(Object Function() call, int Function() fallback, int max) {
  if (_vleNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _vleNoteFailure(e);
    return fallback();
  }
}

/// Live conversation state, surfaced by the composer UI.
enum VoiceLiveState { idle, listening, thinking, speaking }

/// Chat-scoped GPT-Live conversation. Owns one [LiveConversation] (WebRTC
/// peer + data channel) per chat and tracks the host-declared status
/// (chained vs gpt-live). The vendor key stays on the gateway host; this
/// class only talks to the two gateway endpoints.
///
/// Every surface that finishes a turn (chat switch, connection/profile
/// change, app background, sign-out, dispose) must call [stop] or
/// [dispose]. All callbacks and events refuse to fire after teardown so a
/// late session event can never land in a stale composer.
class VoiceLiveEngine extends ChangeNotifier {
  VoiceLiveEngine({
    required this.transport,
    LiveConversation? session,
    this.connectionId,
    this.utteranceSettleDuration = const Duration(milliseconds: 1500),
    this.speechQuietDuration = const Duration(milliseconds: 1500),
  }) : super() {
    _conversation = session ?? GptLiveConversation(transport: transport);
    _wireCallbacks();
    if (connectionId != null) {
      _accountEpoch = ConnectionMutationBarrier.capture(connectionId!);
      ConnectionMutationBarrier.addListener(_onAccountBarrier);
    }
  }

  /// Gateway transport (status + session creation). Not closed by the
  /// engine — the owner controls the lifecycle.
  final GptLiveTransport transport;

  /// Optional connection id for automatic teardown on sign-out / mutation.
  final String? connectionId;

  /// Quiet window after user transcript deltas before checking stop phrases.
  final Duration utteranceSettleDuration;

  /// With no audio level from the peer: how long after the voice's last
  /// output (a transcript fragment, or a reply sent to it) it counts as
  /// done speaking.
  final Duration speechQuietDuration;

  /// The remote track's level said the voice is playing (true) or silent
  /// (false); null until the peer has reported one.
  bool? _audioSpeaking;
  Timer? _speechQuietTimer;

  late final LiveConversation _conversation;

  Object? _accountEpoch;
  GptLiveStatus? _status;
  VoiceLiveState _state = VoiceLiveState.idle;
  bool _muted = false;
  bool _disposing = false;
  bool _stopped = false;
  int _startEpoch = 0;
  Future<bool>? _startFlight;

  String? _delegationId;
  String _spokenRaw = '';
  String _spokenText = '';
  int _spokenCursor = 0;
  final _speechSanitizer = IncrementalSpeechSanitizer();
  String _lastToolLabel = '';
  String _pendingUserUtterance = '';
  Timer? _utteranceSettleTimer;

  LiveConversation get conversation => _conversation;

  GptLiveStatus? get status => _status;

  int get _statusMask {
    final status = _status;
    return _vlePlan(
      () => rust_vle.vleStatusMask(
        hasStatus: status != null,
        isLive: status != null && status.isLive,
        available: status != null && status.available,
      ),
      () =>
          (_status?.isLive == true ? 1 : 0) |
          (_status?.available == true ? 2 : 0) |
          (_status?.isLive == true && _status?.available == true ? 4 : 0),
      7,
    );
  }

  bool get isLive => _statusMask & 1 != 0;
  bool get available => _statusMask & 2 != 0;
  bool get startable => _statusMask & 4 != 0;
  VoiceLiveState get state => _state;
  bool get active => _conversation.active;
  bool get muted => _muted;
  bool get liveOwningMic => startable && active;

  /// The session still holds the capture device: live, or stopped and
  /// waiting for the vendor's goodbye (at most [liveCloseTimeout]). Wake-word
  /// capture stays paused until this is false.
  bool get holdsMicrophone {
    final Object conversation = _conversation;
    final isOwner = conversation is LiveMicrophoneOwner;
    final ownerHolds = conversation is LiveMicrophoneOwner
        ? conversation.holdsMicrophone
        : false;
    final active = !isOwner && _conversation.active;
    return _vlePlan(
          () => rust_vle.vleHoldsMic(
            isOwner: isOwner,
            ownerHolds: ownerHolds,
            active: active,
          ),
          () => conversation is LiveMicrophoneOwner
              ? (conversation.holdsMicrophone ? 1 : 0)
              : (_conversation.active ? 1 : 0),
          1,
        ) ==
        1;
  }

  /// Something to tear down: a session that is live, starting, or closing.
  bool get engaged {
    final active = _conversation.active;
    final holds = !active && holdsMicrophone;
    return _vlePlan(
          () => rust_vle.vleEngaged(
            active: active,
            holds: holds,
            hasFlight: !active && !holds && _startFlight != null,
          ),
          () => _conversation.active || holdsMicrophone || _startFlight != null
              ? 1
              : 0,
          1,
        ) ==
        1;
  }

  String? get delegationId => _delegationId;
  int get startEpoch => _startEpoch;
  int get spokenCursor => _spokenCursor;

  /// Last spoken reply text the engine has sent to the model.
  String get spokenText => _spokenText;

  /// The host's reason the live engine cannot start, if any.
  String? get reason {
    final status = _status;
    final available = status != null && status.available;
    final plan = _vlePlan(
      () => rust_vle.vleReasonPlan(
        hasStatus: status != null,
        available: available,
        hasReason: status != null && !available && status.reason != null,
        isLive: available && status.isLive,
      ),
      () => status == null
          ? 0
          : (!status.available && status.reason != null
                ? 1
                : (status.available && !status.isLive ? 2 : 0)),
      2,
    );
    if (plan == 1) return status!.reason;
    if (plan == 2) return serviceStrings.voice_live_not_enabled;
    return null;
  }

  // callbacks (set by the composer after the engine is created)
  void Function(String id, Map<String, String> prompt)? onDelegation;
  void Function(String message)? onError;
  void Function(String reason)? onClosed;
  void Function()? onStopWord;

  void _wireCallbacks() {
    _conversation.onDelegation = _handleDelegation;
    _conversation.onTranscript = _handleTranscript;
    _conversation.onError = _handleError;
    _conversation.onClosed = _handleClosed;
    final Object conversation = _conversation;
    if (conversation is LiveSpeakingSignal) {
      conversation.onSpeakingChange = _handleSpeakingChange;
    }
  }

  // --- speaking state (Desktop's refreshStatus) ---

  /// The voice produced output: speaking now, and listening (or thinking)
  /// again once it goes quiet.
  void _markSpeaking() {
    final stateSpeaking = _state == VoiceLiveState.speaking;
    if (_vlePlan(
          () => rust_vle.vleMarkQuiet(
            phase: 0,
            stateSpeaking: stateSpeaking,
            audioTrue: false,
          ),
          () => _state != VoiceLiveState.speaking ? 1 : 0,
          1,
        ) ==
        1) {
      _state = VoiceLiveState.speaking;
      notifyListeners();
    }
    _speechQuietTimer?.cancel();
    _speechQuietTimer = Timer(speechQuietDuration, () {
      _speechQuietTimer = null;
      // The remote track says it is still playing: it ends it.
      if (_vlePlan(
            () => rust_vle.vleMarkQuiet(
              phase: 1,
              stateSpeaking: false,
              audioTrue: _audioSpeaking == true,
            ),
            () => _audioSpeaking == true ? 1 : 0,
            1,
          ) ==
          1) {
        return;
      }
      _leaveSpeaking();
    });
  }

  /// Back to what the session is doing once the voice stopped: thinking
  /// while a delegation is in Hermes, listening otherwise.
  void _leaveSpeaking() {
    final active = !_disposing && !_stopped && _conversation.active;
    final stateSpeaking = active && _state == VoiceLiveState.speaking;
    final plan = _vlePlan(
      () => rust_vle.vleLeaveSpeaking(
        disposing: _disposing,
        stopped: !_disposing && _stopped,
        active: active,
        stateSpeaking: stateSpeaking,
        hasDelegation: stateSpeaking && _delegationId != null,
      ),
      () =>
          _disposing ||
              _stopped ||
              !_conversation.active ||
              _state != VoiceLiveState.speaking
          ? 0
          : (_delegationId != null ? 1 : 2),
      2,
    );
    if (plan == 0) return;
    _state = plan == 1 ? VoiceLiveState.thinking : VoiceLiveState.listening;
    notifyListeners();
  }

  void _handleSpeakingChange(bool speaking) {
    final active = !_disposing && !_stopped && _conversation.active;
    final plan = _vlePlan(
      () => rust_vle.vleSpeakingChange(
        disposing: _disposing,
        stopped: !_disposing && _stopped,
        active: active,
        speaking: speaking,
        stateSpeaking: active && speaking && _state == VoiceLiveState.speaking,
      ),
      () => _disposing || _stopped || !_conversation.active
          ? 0
          : (speaking ? (_state != VoiceLiveState.speaking ? 1 : 2) : 3),
      3,
    );
    if (plan == 0) return;
    _audioSpeaking = speaking;
    _speechQuietTimer?.cancel();
    _speechQuietTimer = null;
    if (plan == 1) {
      _state = VoiceLiveState.speaking;
      notifyListeners();
    } else if (plan == 3) {
      _leaveSpeaking();
    }
  }

  void _resetSpeaking() {
    _speechQuietTimer?.cancel();
    _speechQuietTimer = null;
    _audioSpeaking = null;
  }

  void _onAccountBarrier() {
    final id = connectionId;
    final hasId = !_disposing && id != null;
    final isCurrent =
        hasId && ConnectionMutationBarrier.isCurrent(id, _accountEpoch);
    if (hasId && !isCurrent) {
      // Epoch recaptured before the engaged check, as the original does;
      // the plan below is validated before stopNow.
      _accountEpoch = ConnectionMutationBarrier.capture(id);
    }
    final engagedOrNonidle =
        hasId &&
        !isCurrent &&
        (_conversation.active ||
            holdsMicrophone ||
            _state != VoiceLiveState.idle);
    if (_vlePlan(
          () => rust_vle.vleBarrierPlan(
            disposing: _disposing,
            hasId: hasId,
            isCurrent: isCurrent,
            engagedOrNonidle: engagedOrNonidle,
          ),
          () => _disposing || id == null || isCurrent
              ? 0
              : (engagedOrNonidle ? 2 : 1),
          2,
        ) ==
        2) {
      // Sign-out or a connection edit: the session belongs to the account
      // that just changed. Close the peer and stop the tracks at once.
      unawaited(stopNow('signed_out'));
    }
  }

  void _clearUtteranceTimer() {
    _utteranceSettleTimer?.cancel();
    _utteranceSettleTimer = null;
    _pendingUserUtterance = '';
  }

  // --- lifecycle ---

  Future<GptLiveStatus?> _refreshOnce() async {
    final status = parseGptLiveStatus(await transport.status());
    if (_vlePlan(
          () => rust_vle.vleRefreshPost(disposing: _disposing),
          () => _disposing ? 0 : 1,
          1,
        ) ==
        1) {
      _status = status;
      notifyListeners();
    }
    return _status;
  }

  /// Fetch the host-declared status. Returns null when the gateway did not
  /// answer (caller still falls back to chained).
  Future<GptLiveStatus?> refresh() async {
    if (_disposing) return null;
    try {
      return await _refreshOnce();
    } catch (_) {
      return null;
    }
  }

  /// Start the live conversation. Returns false — without throwing — when
  /// the host refuses (chained mode, unavailable, no mic). The caller
  /// decides whether to fall through to the chained composer.
  ///
  /// [status] is a `/voice-live/status` the caller has just read (the
  /// composer reads it to choose the engine); it is used as is, so a start
  /// reads the status once. Without it the engine reads it here.
  Future<bool> start({
    List<Map<String, dynamic>>? history,
    GptLiveStatus? status,
  }) {
    final parked = isParkedAutomotive;
    final disposing = !parked && _disposing;
    // One start at a time: a second tap on Start joins the one in flight
    // instead of cancelling it (or opening a second peer and microphone).
    final flight = !parked && !disposing ? _startFlight : null;
    final gate = _vlePlan(
      () => rust_vle.vleStartGate(
        parked: parked,
        disposing: disposing,
        hasFlight: flight != null,
      ),
      () => parked || _disposing ? 0 : (flight != null ? 1 : 2),
      2,
    );
    if (gate == 0) return Future<bool>.value(false);
    if (gate == 1) return flight!;
    late final Future<bool> run;
    run = _start(history: history, status: status).whenComplete(() {
      if (identical(_startFlight, run)) _startFlight = null;
    });
    return _startFlight = run;
  }

  Future<bool> _start({
    List<Map<String, dynamic>>? history,
    GptLiveStatus? status,
  }) async {
    final epoch = ++_startEpoch;
    if (status != null) {
      _status = status;
      notifyListeners();
    } else {
      await refresh();
    }
    final disposing = _disposing;
    final epochEq = !disposing && epoch == _startEpoch;
    final startableFlag = epochEq && startable;
    final postRefresh = _vlePlan(
      () => rust_vle.vleStartPostRefresh(
        disposing: disposing,
        epochEq: epochEq,
        startable: startableFlag,
        active: startableFlag && _conversation.active,
      ),
      () => _disposing || epoch != _startEpoch
          ? 0
          : (!startable ? 1 : (_conversation.active ? 2 : 3)),
      3,
    );
    if (postRefresh == 0) return false;
    if (postRefresh == 1) {
      onError?.call(reason ?? serviceStrings.voice_live_not_available);
      return false;
    }
    if (postRefresh == 2) return false;
    _stopped = false;
    _clearUtteranceTimer();
    // The conversation dials with the status just read, not a second read.
    final Object conversation = _conversation;
    final current = _status;
    if (conversation is LiveStatusPrimer && current != null) {
      conversation.primeStatus(current);
    }
    final started = await _conversation.start(history: history);
    final dialDisposing = _disposing;
    final dialStopped = !dialDisposing && _stopped;
    final postDial = _vlePlan(
      () => rust_vle.vleStartPostDial(
        disposing: dialDisposing,
        stopped: dialStopped,
        epochEq: !dialDisposing && !dialStopped && epoch == _startEpoch,
        started: started,
      ),
      () => _disposing || _stopped || epoch != _startEpoch
          ? (started ? 1 : 0)
          : (started ? 2 : 3),
      3,
    );
    if (postDial <= 1) {
      // Torn down while starting. The conversation cancels its own start;
      // only a session that still came up is closed here, so a newer start
      // already in flight is left alone.
      if (postDial == 1) await _conversation.forceClose('cancelled');
      return false;
    }
    if (postDial == 2) {
      _resetSpeaking();
      _state = VoiceLiveState.listening;
      _muted = false;
      _delegationId = null;
      _spokenRaw = '';
      _spokenText = '';
      _spokenCursor = 0;
      _lastToolLabel = '';
      notifyListeners();
      return true;
    }
    _state = VoiceLiveState.idle;
    notifyListeners();
    return false;
  }

  void _beginStop() {
    _startEpoch++;
    // The start in flight (if any) is cancelled; a start after this stop is
    // a new one, not a join of the cancelled one.
    _startFlight = null;
    _stopped = true;
    _clearUtteranceTimer();
    _resetSpeaking();
    _delegationId = null;
    _spokenRaw = '';
    _spokenText = '';
    _spokenCursor = 0;
    _lastToolLabel = '';
  }

  /// Stop the live session on the user's request (Stop, a spoken stop
  /// phrase). The session leaves [active] at once; its peer and tracks are
  /// released when the vendor answers `session.close`, or after Desktop's
  /// 15 s fallback ([holdsMicrophone] until then).
  Future<void> stop() async {
    if (_disposing) return;
    _beginStop();
    try {
      await _conversation.close();
    } catch (_) {
      await _conversation.forceClose('stopped');
    }
    if (_vlePlan(
          () => rust_vle.vleStopPost(mode: 0, disposing: _disposing),
          () => _disposing ? 0 : 1,
          1,
        ) ==
        0) {
      return;
    }
    _state = VoiceLiveState.idle;
    _muted = false;
    notifyListeners();
  }

  /// End the live session at once, with no wait for the vendor: sign-out or
  /// a connection edit, a hidden or covered chat, app background.
  Future<void> stopNow([String reason = 'stopped']) async {
    if (_disposing) return;
    _beginStop();
    _state = VoiceLiveState.idle;
    _muted = false;
    try {
      await _conversation.forceClose(reason);
    } catch (_) {}
    if (_vlePlan(
          () => rust_vle.vleStopPost(mode: 1, disposing: _disposing),
          () => _disposing ? 0 : 1,
          1,
        ) ==
        0) {
      return;
    }
    notifyListeners();
  }

  void setMuted(bool muted) {
    if (_disposing || _stopped) return;
    _muted = muted;
    _conversation.setMuted(muted);
    notifyListeners();
  }

  /// Nudges the full-duplex voice model to answer now (Desktop's `stopTurn`).
  void stopTurn() {
    instruct('The user has finished speaking. Respond now to what they said.');
  }

  // --- reply feed ---

  static int _lastSentenceBoundary(String text) {
    var best = -1;
    for (final marker in const ['. ', '! ', '? ']) {
      final idx = text.lastIndexOf(marker, text.length - 2);
      if (idx > best) best = idx;
    }
    return best;
  }

  /// Append the pending reply to the live model. Only the new part of the
  /// text is sent — completed sentences while streaming, everything left on
  /// [flush]. The caller passes the whole pending reply each call; the engine
  /// tracks which of it has already been sent.
  void speak(String text, {String? delegationId, bool flush = false}) {
    final active = !_disposing && !_stopped && _conversation.active;
    final clean = active ? text.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
    final cleanEmpty = active && clean.isEmpty;
    final rawNonempty = active && !cleanEmpty && _spokenRaw.isNotEmpty;
    final pre = _vlePlan(
      () => rust_vle.vleSpeakPre(
        disposing: _disposing,
        stopped: !_disposing && _stopped,
        active: active,
        cleanEmpty: cleanEmpty,
        rawNonempty: rawNonempty,
        startsWithRaw: rawNonempty && clean.startsWith(_spokenRaw),
      ),
      () => _disposing || _stopped || !_conversation.active || clean.isEmpty
          ? 0
          : (_spokenRaw.isNotEmpty && !clean.startsWith(_spokenRaw) ? 2 : 1),
      2,
    );
    if (pre == 0) return;
    if (pre == 2) {
      // The reply changed under us (new turn, re-read). Start over.
      _spokenRaw = '';
      _spokenText = '';
      _spokenCursor = 0;
    }
    _spokenRaw = clean;
    // Incremental: completed sentences are sanitized once, not on every
    // streaming update of the whole pending reply.
    final sanitized = _speechSanitizer.sanitize(clean);
    if (sanitized.isEmpty) return;
    _spokenText = sanitized;
    final cursor = _spokenCursor;
    final boundary = !flush && sanitized.length >= 2
        ? _lastSentenceBoundary(sanitized)
        : -1;
    final send = _vlePlan(
      () => rust_vle.vleSpeakSend(
        flush: flush,
        sanitizedLen: sanitized.length,
        cursor: cursor,
        boundary: boundary,
      ),
      () => flush
          ? (sanitized.length > cursor ? 1 : 0)
          : (sanitized.length < 2
                ? 0
                : ((boundary > cursor ? boundary + 1 : cursor) > cursor
                      ? 2
                      : 0)),
      2,
    );
    if (send == 1) {
      _conversation.speak(
        sanitized.substring(cursor),
        delegationId: delegationId ?? _delegationId,
      );
      _spokenCursor = sanitized.length;
    } else if (send == 2) {
      // Append only completed sentences while streaming; the tail lands on settle.
      final cut = boundary > cursor ? boundary + 1 : cursor;
      _conversation.speak(
        sanitized.substring(cursor, cut),
        delegationId: delegationId ?? _delegationId,
      );
      _spokenCursor = cut;
    }
    // The voice is about to say it; the quiet timer (or the remote track's
    // level) brings the pill back when it is done.
    _markSpeaking();
  }

  /// Flush the held tail (turn settled or chat switched away).
  void flushSpoken({String? delegationId}) {
    speak(_spokenRaw, delegationId: delegationId, flush: true);
  }

  /// Surface tool progress to the voice model.
  void think(String text, {String? delegationId}) {
    final active = !_disposing && !_stopped && _conversation.active;
    final clean = active ? text.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
    final cleanEmpty = active && clean.isEmpty;
    if (_vlePlan(
          () => rust_vle.vleFeedGate(
            mode: 0,
            disposing: _disposing,
            stopped: !_disposing && _stopped,
            active: active,
            cleanEmpty: cleanEmpty,
            eqLast: active && !cleanEmpty && clean == _lastToolLabel,
          ),
          () =>
              _disposing ||
                  _stopped ||
                  !_conversation.active ||
                  clean.isEmpty ||
                  clean == _lastToolLabel
              ? 0
              : 1,
          1,
        ) ==
        0) {
      return;
    }
    _lastToolLabel = clean;
    _conversation.think(clean, delegationId: delegationId ?? _delegationId);
  }

  /// Instruction to the model (e.g. "finish and respond now").
  void instruct(String text) {
    final active = !_disposing && !_stopped && _conversation.active;
    final clean = active ? text.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
    if (_vlePlan(
          () => rust_vle.vleFeedGate(
            mode: 1,
            disposing: _disposing,
            stopped: !_disposing && _stopped,
            active: active,
            cleanEmpty: active && clean.isEmpty,
            eqLast: false,
          ),
          () => _disposing || _stopped || !_conversation.active || clean.isEmpty
              ? 0
              : 1,
          1,
        ) ==
        0) {
      return;
    }
    _conversation.instruct(clean);
  }

  /// Turn settled (the composer stopped streaming replies). Back to
  /// listening, unless the remote track says the voice is still playing it
  /// (Desktop's refreshStatus); the end of that audio brings it back.
  void settle() {
    final disposing = _disposing;
    final stopped = !disposing && _stopped;
    if (disposing || stopped) {
      _vlePlan(
        () => rust_vle.vleSettlePlan(
          disposing: disposing,
          stopped: stopped,
          audioTrue: false,
          stateSpeaking: false,
          stateThinking: false,
        ),
        () => 0,
        3,
      );
      return;
    }
    // Flush first, then branch on the post-flush audio/state, exactly
    // as the original; the plan is validated before the branch effects.
    flushSpoken();
    final plan = _vlePlan(
      () => rust_vle.vleSettlePlan(
        disposing: disposing,
        stopped: stopped,
        audioTrue: _audioSpeaking == true,
        stateSpeaking: _state == VoiceLiveState.speaking,
        stateThinking: _state == VoiceLiveState.thinking,
      ),
      () => _audioSpeaking == true && _state == VoiceLiveState.speaking
          ? 1
          : (_state == VoiceLiveState.thinking ||
                    _state == VoiceLiveState.speaking
                ? 2
                : 3),
      3,
    );
    if (plan == 1) {
      _speechQuietTimer?.cancel();
      _speechQuietTimer = null;
    } else if (plan == 2) {
      _speechQuietTimer?.cancel();
      _speechQuietTimer = null;
      _state = VoiceLiveState.listening;
      notifyListeners();
    }
    _delegationId = null;
    _spokenRaw = '';
    _spokenText = '';
    _spokenCursor = 0;
    _lastToolLabel = '';
  }

  // --- internal event wiring ---

  void _handleTranscript(LiveFragment fragment) {
    final active = !_disposing && !_stopped && _conversation.active;
    final speakerAssistant = active && fragment.speaker == 'assistant';
    final plan = _vlePlan(
      () => rust_vle.vleTranscriptPlan(
        disposing: _disposing,
        stopped: !_disposing && _stopped,
        active: active,
        speakerAssistant: speakerAssistant,
        textNonempty: speakerAssistant && fragment.text.trim().isNotEmpty,
        speakerUser: active && !speakerAssistant && fragment.speaker == 'user',
      ),
      () => _disposing || _stopped || !_conversation.active
          ? 0
          : (fragment.speaker == 'assistant'
                ? (fragment.text.trim().isNotEmpty ? 1 : 2)
                : (fragment.speaker != 'user' ? 0 : 3)),
      3,
    );
    if (plan == 1) {
      _markSpeaking();
      return;
    }
    if (plan != 3) return;
    _pendingUserUtterance += fragment.text;
    _utteranceSettleTimer?.cancel();
    final epoch = _startEpoch;
    _utteranceSettleTimer = Timer(utteranceSettleDuration, () {
      _utteranceSettleTimer = null;
      final utterance = _pendingUserUtterance;
      _pendingUserUtterance = '';
      final active = !_disposing && !_stopped && _conversation.active;
      final epochEq = active && epoch == _startEpoch;
      if (_vlePlan(
            () => rust_vle.vleUtteranceTimer(
              disposing: _disposing,
              stopped: !_disposing && _stopped,
              active: active,
              epochEq: epochEq,
              isStop: epochEq && isVoiceStopCommand(utterance),
            ),
            () =>
                _disposing ||
                    _stopped ||
                    !_conversation.active ||
                    epoch != _startEpoch
                ? 0
                : (isVoiceStopCommand(utterance) ? 2 : 1),
            2,
          ) ==
          2) {
        unawaited(stop());
        onStopWord?.call();
      }
    });
  }

  void _handleDelegation(String id, Map<String, String> prompt) {
    final disposing = _disposing;
    final stopped = !disposing && _stopped;
    final gateOpen = !disposing && !stopped;
    if (gateOpen) _clearUtteranceTimer();
    final utterance = gateOpen ? (prompt['prompt'] ?? '').trim() : '';
    final utteranceNonempty = gateOpen && utterance.isNotEmpty;
    final plan = _vlePlan(
      () => rust_vle.vleDelegationPlan(
        disposing: disposing,
        stopped: stopped,
        utteranceNonempty: utteranceNonempty,
        isStop: utteranceNonempty && isVoiceStopCommand(utterance),
      ),
      () => disposing || stopped
          ? 0
          : (utterance.isNotEmpty && isVoiceStopCommand(utterance) ? 1 : 2),
      2,
    );
    if (plan == 0) return;
    if (plan == 1) {
      unawaited(stop());
      onStopWord?.call();
      return;
    }
    _delegationId = id;
    _state = VoiceLiveState.thinking;
    _spokenRaw = '';
    _spokenText = '';
    _spokenCursor = 0;
    _lastToolLabel = '';
    notifyListeners();
    onDelegation?.call(id, prompt);
  }

  void _handleError(String message, bool fatal) {
    if (_disposing || _stopped) return;
    onError?.call(message);
  }

  void _handleClosed(String reason, int? usageSeconds) {
    // A session this engine stopped itself has now released its peer and
    // microphone: listeners re-sync (wake resumes), but only a close the
    // user did not ask for is announced.
    final stoppedHere = !_disposing && _stopped;
    final plan = _vlePlan(
      () => rust_vle.vleClosedPlan(
        disposing: _disposing,
        stoppedHere: stoppedHere,
      ),
      () => _disposing ? 0 : (_stopped ? 1 : 2),
      2,
    );
    if (plan == 0) return;
    _clearUtteranceTimer();
    _resetSpeaking();
    _state = VoiceLiveState.idle;
    _muted = false;
    _delegationId = null;
    _spokenText = '';
    notifyListeners();
    if (plan == 2) onClosed?.call(reason);
  }

  @override
  void dispose() {
    _disposing = true;
    _stopped = true;
    _startEpoch++;
    _clearUtteranceTimer();
    _resetSpeaking();
    if (connectionId != null) {
      ConnectionMutationBarrier.removeListener(_onAccountBarrier);
    }
    _conversation.dispose();
    super.dispose();
  }
}
