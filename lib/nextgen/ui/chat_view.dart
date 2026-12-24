// The NextGen chat: Kyllene's transcript (markdown replies with collapsible
// thinking and tool rows), status line, inline approval/question panel and the
// pill composer (model chip, dictation, send/stop, steer or queue while busy).
import 'dart:async';
import 'dart:io';
import '../../core/workspace/terminal_chat_link.dart';
import '../../core/services/hermes_deeplink.dart'
    show HermesDeepLinkPlanError, appendComposerPrefill;
import '../../core/services/connection_manager.dart';
import '../../core/services/verbose_mode_preference.dart';
import '../../core/services/voice_locale.dart';
import '../../core/services/remote_workspace.dart' show RemoteWorkspaceOwner;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../core/parked_automotive.dart';
import '../../core/models/attachment_draft.dart';
import '../../core/preview/chat_preview.dart';
import '../../core/render/render_scope.dart';
import '../../core/capabilities/capability_admin.dart';
import '../../core/render/catalog_install.dart';
import '../../core/render/rich_transcript.dart';
import '../../core/render/setup_beat.dart';
import '../../core/screens/workspace_workers_screen.dart';
import '../../core/screens/gateway_queue_screen.dart';
import '../../core/screens/kanban_board_screen.dart';
import '../../core/widgets/kanban_dock.dart';
import '../../core/screens/bots_screen.dart';
import '../../core/services/remote_files_client.dart';
import '../../core/services/legal_links.dart';
import '../../core/utils/delivered_files.dart';
import '../../core/utils/speech_text.dart' show SpeechTextPlanError;
import '../../core/utils/media_tags.dart';
import '../../core/widgets/chat_presence.dart';
import '../../core/widgets/desktop_shortcuts.dart';
import '../../core/widgets/transcript_reader.dart';
import '../../core/widgets/transcript_body.dart';
import '../../core/services/chat_presentation_state.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/composer_prompt_recall.dart';
import '../../core/widgets/rewind_dialogs.dart';
import '../../core/composer/composer_commands.dart';
import '../../core/composer/composer_drag.dart';
import '../../core/composer/composer_intake.dart';
import '../../core/composer/agent_mentions.dart';
import '../../core/composer/os_intake.dart';
import '../../core/services/ws_client.dart' show JsonRpcError;
import '../../core/composer/context_status.dart';
import '../../core/composer/reference_completion.dart';
import 'markdown_runs.dart';
export 'markdown_runs.dart' show ngSplitCodeFences, ngCodeFenceParts;
import '../../core/composer/failure_recovery.dart';
import '../../core/widgets/composer_context_status.dart';
import 'status_clock.dart';
import '../../core/widgets/composer_drop_surface.dart';
import '../../core/widgets/composer_reference_assist.dart';
import '../../core/widgets/failure_recovery_card.dart';
import '../../core/widgets/prompt_snippet_sheet.dart';
import '../../core/widgets/resume_session_picker.dart';
import '../../core/widgets/orphan_draft_recovery.dart';
import '../../core/widgets/markdown_code_block.dart';
import '../../core/widgets/markdown_link_handler.dart';
import '../../core/widgets/media_artifact_card.dart';
import '../../core/widgets/attachment_audio_preview.dart';
import '../../core/utils/audio_file_references.dart';
import '../../core/widgets/slash_command_highlight.dart';
import '../../core/presentation/companion_draft.dart';
import '../../core/presentation/petdex.dart';
import '../../core/presentation/presentation_chrome.dart';
import '../../core/presentation/radio.dart' show showAresRadioSheet;
import '../../core/presentation/reading_controls.dart';
import '../../core/presentation/transcript_reading.dart';
import '../../core/widgets/session_files_view.dart';
import '../../core/widgets/session_history_page.dart';
import '../../core/widgets/git_review_pane.dart';
import '../../core/models/turn_changed_files.dart';
import '../../core/controllers/voice_composer_controller.dart';
import '../../core/services/android_voice_composer_adapter.dart';
import '../../core/services/auto_speak_replies.dart';
import '../../core/services/client_direct_voice.dart';
import '../../core/services/client_direct_voice_speaker.dart';
import '../../core/services/connection_mutation_barrier.dart';
import '../../core/services/gateway_wake_word.dart';
import '../../src/rust/api/chat_view.dart' as rust_cv;
import '../../core/services/gpt_live_conversation.dart';

import '../../core/services/voice_live_engine.dart';
import '../../core/services/voice_live_mode.dart';
import '../../core/services/wake_voice_request.dart';
import '../../core/utils/voice_stop_word.dart';
import '../../core/widgets/barge_in_indicator.dart';
import '../../core/widgets/gateway_wake_controls.dart';
import '../../core/widgets/voice_composer_controls.dart';
import '../../core/widgets/voice_live_controls.dart';
import '../../core/services/attachment_controller.dart' show attachmentMimeType;
import '../../core/services/attachment_draft_service.dart';
import '../../core/services/composer_draft_store.dart';
import '../../core/widgets/client_held_queue_bar.dart';
import '../../core/widgets/prepared_image_recovery.dart';
import '../../core/services/prepared_image_store.dart';
import '../../core/services/voice_composer_adapter.dart';
import '../data/chat_controller.dart';
import '../data/nextgen_gateway.dart';
import '../data/read_aloud.dart';
import 'read_aloud_segment_caption.dart';
import '../data/silent_reply.dart';
import '../data/slash_catalog.dart';
import '../data/session_links.dart';
import '../data/slash_exec.dart';
import '../../core/models/slash_command.dart';
import '../../core/services/slash_command_errors.dart';
import '../theme/nextgen_theme.dart';
import 'model_sheet.dart';
import 'provider_logos.dart';
import '../data/model_capabilities.dart';
import 'nextgen_scope.dart';
import 'project_greeting.dart';
import 'discover_page.dart';
import 'session_dock.dart';
import 'session_link_open.dart';
import 'sessions_sidebar.dart';
import 'slash_command_info.dart';
import 'brand.dart';
import 'slash_suggestions.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import 'generation_speed_scope.dart';
import '../../core/services/android_share_intent_service.dart';
import '../../core/desktop/screen_capture.dart';
import '../data/reply_segments.dart';
import '../nextgen_preferences.dart' show nextGenSeparateReplyBubbles;

part 'reply_bubbles_view.dart';

/// CV1 chat-view decisions are Rust-only (jalur cepat): no Dart fallback
/// duplicate, no latch, no fallback-counter record. A native throw is a
/// contract breach and throws fail-loud, tagged [_CvPlanError] so
/// catch-all callers can rethrow it instead of swallowing it as an
/// ordinary failure. Accepted side effect: where the old fallback
/// silently recomputed the decision in Dart, a native failure now
/// surfaces as a throw at the call site (listeners, build, lifecycle,
/// and send paths included) — intentional Rust-only behaviour, never a
/// silent Dart recomputation. Sites where a throw would skip a
/// mandatory cleanup carry an explicit fence (cleanup, then rethrow):
/// the `_loadBreakdown` catch-all and finally, and the background
/// branch of `didChangeAppLifecycleState`.
class _CvPlanError extends StateError {
  _CvPlanError(super.message);
}

bool _cvBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _CvPlanError('cv1 native failure: $e');
  }
}

int _cvCode(Object Function() call, int max) => _cv2Plan(call, max);

/// CV2 chat-view plans are Rust-only (jalur cepat): no Dart fallback
/// duplicate, no latch, no fallback-counter record. The plan code is
/// validated to 0..max before any side effect; decline (-1) /
/// out-of-range is a contract breach and a native throw is tagged the
/// same way, both fail-loud as [_CvPlanError]. That includes the
/// scroll/ticker listeners and the build site: a plan throw there is
/// intentional Rust-only behaviour, never a silent Dart recomputation.
/// Sites where a throw would skip a mandatory cleanup carry an
/// explicit fence (cleanup, then rethrow).
int _cv2Plan(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _CvPlanError('cv2 plan native failure: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _CvPlanError('cv2 plan decline/out-of-range: $code (max $max)');
  }
  return code;
}

/// Display-only [SILENT] suppression (Ares v5.5 Bubbles, upstream
/// e372d6c7): an assistant row whose text is the silent token (or, while
/// streaming, a prefix of it) never shows the token, its action row, or
/// its reaction strip; the whole row is hidden only when it carries no
/// tools and no reasoning, so a silent reply that did work still shows
/// that work. The item stays in `chat.items`;
/// nothing is removed from the data, only from display, transcript
/// entries, auto-read, live voice feed, and voice-history seeding.
bool _ngSilentRowSuppressed(NgAssistantItem item) =>
    item.tools.isEmpty &&
    item.reasoning.trim().isEmpty &&
    ngIsSilentStreamingText(item.text, open: item.open);

/// Whether assistant [text] must never be spoken or seeded into voice
/// history, regardless of tools/reasoning on the row.
bool _ngSilentSpeechSuppressed(NgAssistantItem item) =>
    ngIsSilentStreamingText(item.text, open: item.open);

class NgChatView extends StatefulWidget {
  const NgChatView({
    super.key,
    required this.chat,
    this.onOpenSidebar,
    this.onClose,
    this.sessions,
    this.loadSessions,
    this.onNewChat,
    this.onOpenSessionId,
    this.onResume,
    this.onOpenCommandPalette,
    this.readAloudFactory,
    this.wakeController,
    this.voiceModeController,
    this.voiceLiveEngineFactory,
    this.voiceComposerAdapter,
    this.screenCapture,
    this.initialSharedPayload,
  });

  /// One-shot share intake, owned by this freshly opened draft.
  final AndroidSharePayload? initialSharedPayload;

  final NgChatController chat;
  final VoidCallback? onOpenSidebar;
  final VoidCallback? onClose;

  /// The sidebar's list, for a dot on its button while other chats are unread.
  final NgSessionsModel? sessions;

  /// The connection's chats for `/resume`, read when the picker opens, for a
  /// view with no sidebar list of its own (a parallel pane, a pop-out).
  final Future<List<Session>> Function()? loadSessions;
  final VoidCallback? onNewChat;
  final void Function(String sessionId, {String? title})? onOpenSessionId;
  final void Function(String id, String title)? onResume;
  final VoidCallback? onOpenCommandPalette;

  /// Test hook: supplies the read-aloud controller (e.g. a fake speaker).
  @visibleForTesting
  final NgReadAloud Function()? readAloudFactory;

  /// Test hook: overrides `chat.gateway.wakeWord`.
  @visibleForTesting
  final GatewayWakeWordController? wakeController;

  /// Test hook: overrides `chat.gateway.voiceLiveMode`.
  @visibleForTesting
  final VoiceLiveModeController? voiceModeController;

  /// Test hook: overrides the per-chat [VoiceLiveEngine].
  @visibleForTesting
  final VoiceLiveEngine Function(GptLiveTransport transport)?
  voiceLiveEngineFactory;

  /// Test hook: overrides the per-chat manual dictation adapter.
  @visibleForTesting
  final VoiceComposerAdapter? voiceComposerAdapter;

  /// Desktop screen capture; tests pass a fake-channel controller.
  final ScreenCaptureController? screenCapture;

  @override
  State<NgChatView> createState() => _NgChatViewState();
}

class _NgChatViewState extends State<NgChatView>
    with WidgetsBindingObserver, TerminalComposerAttachment<NgChatView> {
  bool _companionLeftDuringTurn = false;
  bool _companionUnread = false;

  @override
  SavedConnection get terminalConnection => chat.gateway.connection;
  @override
  String? get terminalSession => chat.storedId;
  @override
  RemoteWorkspaceOwner get terminalOwner => chat.gateway.workspace;
  @override
  TextEditingController get terminalComposer => _input;

  /// A fresh files client per card: cards close theirs when done, so they
  /// must not share the gateway's own dashboard connection.
  RemoteFilesDataSource _filesClient() {
    return NgScope.of(context).gateway.createFilesClient(
      sessionId: chat.storedId,
      maxDownloadBytes: maxAttachmentDownloadBytes,
    );
  }

  Future<WidgetHtmlSource?> _readWidgetHtml(String path) async {
    if (!mounted) return null;
    final client = _filesClient();
    try {
      final preview = await client.readText(path);
      if (preview.binary) return null;
      return WidgetHtmlSource(preview.text, truncated: preview.truncated);
    } catch (_) {
      return null;
    } finally {
      if (client is RemoteFilesClient) client.close();
    }
  }

  /// Installs a failed catalog plugin again after its operation settled,
  /// through the capabilities install of the chat's own connection and
  /// profile (not the active one, which may be another connection) into the
  /// row's own target profile, as Desktop's retrySettled does through the
  /// owner of the request's session.
  Future<CatalogRetryResult> _retryCatalogRow(CatalogRow row) async {
    final gateway = chat.gateway;
    final admin = CapabilityAdmin.fromDashboard(
      gateway.dashboard,
      profile: gateway.profile,
      // The chat's own socket: a settled card belongs to a live chat.
      rpc: (method, params) =>
          gateway.call(method, params, timeout: const Duration(minutes: 3)),
    );
    final mutation = await admin.installCatalogPlugin(
      row.name,
      profile: row.targetProfile,
      force: row.approvedForce,
      enable: row.approvedEnable,
      ref: row.approvedRef,
    );
    return CatalogRetryResult(
      ok: mutation.ok,
      message:
          mutation.message ??
          (mutation.lines.isEmpty ? null : mutation.lines.join('\n')),
    );
  }

  /// A widget may continue only an idle chat, as in Classic: a running
  /// turn, dictation, an attachment being prepared or a stale owner
  /// refuses it rather than steering or queueing a hidden prompt.
  Future<void> _deliverWidgetIntent(String prompt) async {
    if (_cvBool(
      () => rust_cv.cvWidgetIntentRefused(
        mounted: mounted,
        running: chat.running,
        listening: _listening,
        preparing: _preparing,
        draftOwnerCurrent: chat.draftOwnerCurrent,
      ),
    )) {
      throw StateError('undelivered');
    }
    final accepted = await chat.send(prompt, hidden: true);
    if (!accepted) throw StateError('undelivered');
  }

  static const _breakdownPollInterval = Duration(seconds: 5);
  static const _maxBreakdownPollErrors = 3;

  final _input = SlashCommandHighlightController();
  bool _showSessionFiles = false;
  final _promptRecall = ComposerPromptRecall();
  StatusBarLayout _status = StatusBarLayout.defaults();
  ContextReading? _breakdown;
  bool _breakdownLoading = false;
  bool _breakdownInFlight = false;
  bool _breakdownRefreshPending = false;
  int _breakdownGeneration = 0;
  int _breakdownActiveRequest = 0;
  int _breakdownConsecutiveErrors = 0;
  Timer? _breakdownPollTimer;
  String? _lastBreakdownRuntimeId;
  int _contextReadingSeq = 0;
  int _usageContextSeq = 0;
  int _breakdownContextSeq = 0;
  NgUsage? _lastObservedUsage;
  late ComposerDraftWriter _draftWriter;
  String _lastText = '';
  bool _hydrating = false;
  Timer? _checkpoint;

  void _openDraft() {
    _draftWriter = chat.gateway.draftPresentation
        .chatFor(chat.draftKey)
        .openWriter(
          deviceLocal: chat.isNew,
          onBindingChanged: () => unawaited(_restoreDraft()),
        );
    unawaited(_restoreDraft());
  }

  /// Puts a `hermes://` link's prefill after whatever the composer holds or
  /// the draft store has (an unsent draft is never replaced). Reads the
  /// draft first so a restore that has not landed yet is not lost.
  Future<void> _applyLinkPrefill(String prefill) async {
    final writer = _draftWriter;
    String? draft;
    try {
      draft = await writer
          .read(requireProvenance: true)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      draft = null;
    }
    if (_cv2Plan(
          () => rust_cv.cv2PrefillDrop(
            mounted: mounted,
            writerSame: identical(writer, _draftWriter),
          ),
          1,
        ) ==
        1) {
      return;
    }
    final current = _input.text;
    final base = current.trim().isNotEmpty ? current : (draft ?? '');
    final String text;
    try {
      text = appendComposerPrefill(base, prefill);
    } on HermesDeepLinkPlanError {
      return;
    }
    if (text == current) return;
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _restoreDraft() async {
    final writer = _draftWriter;
    final revision = writer.revision;
    final text = await writer.read(requireProvenance: true);
    if (_cvBool(
      () => rust_cv.cvRestoreDraftRefused(
        mounted: mounted,
        writerCurrent: writer.isCurrent,
        draftOwnerCurrent: chat.draftOwnerCurrent,
        textNull: text == null,
        revisionUnchanged: revision == writer.revision,
        inputNonempty: _input.text.isNotEmpty,
      ),
    )) {
      return;
    }
    if (text!.isEmpty) {
      await _continueNewChatDraft(writer, revision);
      return;
    }
    _hydrating = true;
    try {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } finally {
      _hydrating = false;
    }
  }

  /// A new chat continues what was typed into the last never-sent chat, so
  /// leaving a new chat for another one and coming back loses nothing.
  Future<void> _continueNewChatDraft(
    ComposerDraftWriter writer,
    (int, int) revision,
  ) async {
    if (_cv2Plan(
          () => rust_cv.cv2ContinueDraftGate(
            isNew: chat.isNew,
            itemsEmpty: chat.items.isEmpty,
          ),
          1,
        ) ==
        1) {
      return;
    }
    final handle = writer.draftHandle..newChat = true;
    final carried = await ComposerDraftStore.newChatDraftFor(handle);
    if (_cvBool(
      () => rust_cv.cvContinueDraftRefused(
        carriedNull: carried == null,
        mounted: mounted,
        writerCurrent: writer.isCurrent,
        draftOwnerCurrent: chat.draftOwnerCurrent,
        isNew: chat.isNew,
        listening: _listening,
        preparing: _preparing,
        draftsNonempty: _drafts.isNotEmpty,
        revisionUnchanged: revision == writer.revision,
        inputNonempty: _input.text.isNotEmpty,
      ),
    )) {
      return;
    }
    // Set as an edit, not a restore: the text is now this chat's own draft.
    _input.value = TextEditingValue(
      text: carried!.text,
      selection: TextSelection.collapsed(offset: carried.text.length),
    );
    await writer.flush();
    await ComposerDraftStore.dropNewChatDraft(
      handle,
      source: carried.source,
      text: carried.text,
    );
  }

  void _onDraftEdit() {
    if (!_mentionNamesRequested &&
        _mentionLoadAttempts < 3 &&
        _input.text.contains('@')) {
      _mentionNamesRequested = true;
      _mentionLoadAttempts++;
      unawaited(_loadMentionNames());
    }
    _promptRecall.editorChanged();
    final paste = _pendingPaste;
    _pendingPaste = null;
    if (_cv2Plan(
              () => rust_cv.cv2PasteCommit(
                pastePresent: paste != null,
                hydrating: _hydrating,
                containsPaste:
                    paste != null && _input.text.contains(paste.text),
              ),
              1,
            ) ==
            1 &&
        paste != null) {
      // The pasted text is committed now; intake may replace it safely.
      unawaited(_consumePaste(paste));
    }
    final text = _input.text;
    if (_cv2Plan(
          () => rust_cv.cv2VoicePauseClear(
            bound: _voiceComposerBound,
            listening: _voiceComposer.listening,
            paused: _voiceComposer.paused,
            textTrimEmpty: text.trim().isEmpty,
          ),
          1,
        ) ==
        1) {
      _voiceComposer.clearPaused();
    }
    if (text == _lastText) return;
    _lastText = text;
    if (_cv2Plan(
          () => rust_cv.cv2DraftEditDrop(
            hydrating: _hydrating,
            ownerCurrent: chat.draftOwnerCurrent,
          ),
          1,
        ) ==
        1) {
      return;
    }
    _draftWriter.draftHandle.newChat = chat.isNew && chat.items.isEmpty;
    _draftWriter.edit(text);
    _checkpoint?.cancel();
    _checkpoint = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(_draftWriter.flush()),
    );
  }

  bool _openGit = false;
  String? _gitFocus;

  /// The composer's command catalogue: it decides both the highlight and
  /// whether a sent `/command` runs on the gateway.
  final _slashCatalog = NgSlashCatalog();

  /// Whether the `/` suggestions box is showing (it keeps the command info
  /// card away).
  bool _suggestionsOpen = false;
  final _focus = FocusNode();
  final _reader = GlobalKey<TranscriptReaderState>();
  final _scroll = ScrollController();
  Timer? _ticker;

  /// Files picked for the next message.
  final List<AttachmentDraft> _drafts = [];
  final _preview = PreviewSlot();
  int _imageDraftRevision = 0;
  Object? _imageRestoreRevision() =>
      mounted &&
          !_preparing &&
          !_listening &&
          !chat.running &&
          _drafts.isEmpty &&
          _input.text.isEmpty &&
          chat.imageTarget != null
      ? (
          chat,
          chat.imageTarget!.key,
          _imageDraftRevision,
          _draftWriter.revision,
        )
      : null;
  bool _preparing = false;
  final _imagePicker = ImagePicker();

  late final VoiceComposerController _voiceComposer;
  bool _voiceComposerBound = false;
  bool _startingDictation = false;
  bool _wasDictating = false;
  int _dictationIntent = 0;
  bool get _listening => _voiceComposerBound && _voiceComposer.listening;

  VoiceLiveEngine? _liveEngine;
  VoiceLiveModeController? _boundVoiceMode;
  Timer? _liveReplyTimer;
  String? _liveDelegationId;
  int _livePriorItemCount = 0;
  bool _liveTurnObserved = false;
  DateTime? _liveSubmittedAt;

  /// Counts live-voice teardowns, so a start that was cancelled by one is
  /// told apart from a start the host refused.
  int _liveTeardowns = 0;

  /// One read-aloud engine for this transcript: the reading reply's action
  /// row shows Stop, and starting another reply stops the current one.
  late final NgReadAloud _readAloud;

  NgChatController get chat => widget.chat;

  /// Insert-only @-picker names, loaded lazily on the first '@' typed in
  /// this chat (never on mount: a profiles.list per chat open pollutes
  /// the wire and every call-recording test); failure stays empty.
  List<String> _mentionNames = const [];
  bool _mentionNamesRequested = false;

  /// Bounded retry: a dead gateway must not turn every keystroke with
  /// '@' into another profiles.list RPC. Reset on chat change/success.
  int _mentionLoadAttempts = 0;

  // The gateway's voice controllers, read once per gateway. A view can
  // outlive its gateway by a frame (a connection switch disposes it first):
  // it keeps the controllers it bound, which are inert once disposed, and
  // never builds a fresh one on the disposed gateway.
  NextGenGateway? _voiceGateway;
  GatewayWakeWordController? _gatewayWake;
  VoiceLiveModeController? _gatewayVoiceMode;

  NextGenGateway _currentVoiceGateway() {
    final gateway = chat.gateway;
    if (!identical(gateway, _voiceGateway)) {
      _voiceGateway = gateway;
      _gatewayWake = null;
      _gatewayVoiceMode = null;
    }
    return gateway;
  }

  GatewayWakeWordController get _wake {
    if (widget.wakeController case final controller?) return controller;
    final gateway = _currentVoiceGateway();
    return _gatewayWake ??= gateway.wakeWord;
  }

  VoiceLiveModeController get _voiceMode {
    if (widget.voiceModeController case final controller?) return controller;
    final gateway = _currentVoiceGateway();
    return _gatewayVoiceMode ??= gateway.voiceLiveMode;
  }

  void _bindWake() {
    _wake.bindSessionId(chat.storedId ?? chat.runtimeId);
    _wake.onWakeDetected = _onWakeDetected;
    _syncWakeVoicePause();
  }

  void _syncWakeVoicePause() {
    // A stopped session keeps the capture device until the vendor answers
    // its goodbye (or the 15 s fallback): wake resumes only once it is free.
    _wake.setPausedForVoice(
      _cvBool(
        () => rust_cv.cvWakePausedForVoice(
          listening: _listening,
          startingDictation: _startingDictation,
          composerBound: _voiceComposerBound,
          composerStarting: _voiceComposer.starting,
          composerReleasing: _voiceComposer.releasing,
          reading: _readAloud.readingKey != null,
          liveActive: _liveEngine?.active ?? false,
          liveHoldsMic: _liveEngine?.holdsMicrophone ?? false,
        ),
      ),
    );
  }

  /// As Desktop's `wake.detected` handling (app/contrib/wiring.tsx): a phrase
  /// enrolled by another profile is answered in THAT profile's chat, and a
  /// fresh session is a new view. Either way the voice starts on the new
  /// view once it is showing, never in the chat that merely heard it.
  void _onWakeDetected(WakeDetectedEvent event) {
    final gateway = chat.gateway;
    final target = event.profile;
    final plan = _cvCode(
      () => rust_cv.cvWakeDetectedPlan(
        mounted: mounted,
        targetPresent: target != null,
        profileDiffersGuarded:
            mounted &&
            target != null &&
            wakeProfileKey(target) != wakeProfileKey(gateway.profile),
        startNewSession: event.startNewSession,
        isNew: chat.isNew,
        hasOnNewChat: widget.onNewChat != null,
      ),
      3,
    );
    if (plan == 0) return;
    if (plan == 1) {
      _routeWakeToProfile(target!, freshSession: event.startNewSession);
      return;
    }
    if (plan == 2) {
      WakeVoiceRequest.request(
        connectionId: gateway.connection.id,
        profile: gateway.profile,
        freshSession: true,
      );
      widget.onNewChat!();
      // The fresh chat is another view; it takes the request once it shows.
      // Should the shell keep this view instead, nothing starts here and
      // wake goes back to listening.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncWakeVoicePause();
      });
      return;
    }
    _startWakeVoice();
  }

  /// Hands a wake phrase of another profile to the saved gateway that
  /// reaches it on the same machine. With none saved, nothing starts.
  void _routeWakeToProfile(String profile, {required bool freshSession}) {
    final scope = context.getInheritedWidgetOfExactType<NgScope>();
    final match = scope == null
        ? null
        : wakeConnectionForProfile(
            scope.connections,
            from: chat.gateway.connection,
            profile: profile,
          );
    final plan = _cvCode(
      () => rust_cv.cvWakeRoutePlan(
        scopePresent: scope != null,
        matchPresentGuarded: scope != null && match != null,
        barrierPendingGuarded:
            match != null && ConnectionMutationBarrier.isPending(match.id),
      ),
      1,
    );
    if (plan == 0) {
      ngToast(context, ngL.wake_word_other_profile(profile.trim()));
      // Nothing took the microphone: wake listens again.
      _syncWakeVoicePause();
      return;
    }
    WakeVoiceRequest.request(
      connectionId: match!.id,
      profile: match.gatewayProfile,
      freshSession: freshSession,
    );
    unawaited(
      scope!.switchTo(match.id).catchError((Object _) {
        WakeVoiceRequest.clear();
      }),
    );
  }

  /// Takes a wake request routed to this view's owner: after a profile
  /// switch or a new chat, the view that now shows the chat starts voice.
  void _maybeTakeWakeVoice() {
    final gateway = chat.gateway;
    final pending = !mounted
        ? null
        : WakeVoiceRequest.pendingFor(
            connectionId: gateway.connection.id,
            profile: gateway.profile,
          );
    final plan = _cvCode(
      () => rust_cv.cvWakeTakePlan(
        mounted: mounted,
        pendingPresentGuarded: mounted && pending != null,
        pendingFreshGuarded: pending != null && pending.freshSession,
        // `== false`, not `!= true`: no ModalRoute counts as current.
        routeNotCurrentGuarded:
            pending != null && ModalRoute.isCurrentOf(context) == false,
        isNew: chat.isNew,
        hasOnNewChat: widget.onNewChat != null,
      ),
      5,
    );
    if (plan == 3) {
      // The gateway opened on an existing chat: ask for the fresh one; its
      // view takes the request.
      widget.onNewChat!();
      return;
    }
    if (plan != 4 && plan != 5) return;
    if (!WakeVoiceRequest.take(
      connectionId: gateway.connection.id,
      profile: gateway.profile,
      isNewChat: plan == 4,
    )) {
      return;
    }
    _startWakeVoice();
  }

  void _startWakeVoice() {
    // A view that has only just mounted does not know the host's voice mode
    // yet; the conversation start reads it first and then picks the engine.
    final plan = _cvCode(
      () => rust_cv.cvStartWakeVoicePlan(
        mounted: mounted,
        liveActive: _liveEngine?.active == true,
        hasStatus: _voiceMode.hasStatus,
        effectiveGptLive: _voiceMode.effectiveMode == 'gpt-live',
        listening: _listening,
      ),
      3,
    );
    if (plan == 1) {
      unawaited(_startVoiceConversation());
    } else if (plan == 2) {
      unawaited(_toggleDictation());
    }
  }

  Future<void> _loadMentionNames() async {
    final owner = chat;
    try {
      final raw = await owner.gateway.call('profiles.list', {
        'include_sessions': false,
      });
      if (!mounted || !identical(owner, widget.chat)) return;
      if (raw['profiles'] is! List) {
        // Malformed roster: allow a retry on the next '@' edit instead of
        // leaving the picker nameless for this chat's whole lifetime.
        _mentionNamesRequested = false;
        return;
      }
      _mentionLoadAttempts = 0;
      setState(() {
        _mentionNames = mentionNamesFromRoster(raw);
      });
    } catch (_) {
      // Reference-only picker remains; never invent names. Retry is
      // allowed on the next '@' edit (a transient gateway failure must
      // not disable mention names until the chat is reopened).
      if (mounted && identical(owner, widget.chat)) {
        _mentionNamesRequested = false;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CompanionDraft.pending.addListener(_applyCompanionDraft);
    _openDraft();
    _voiceComposer = VoiceComposerController(
      textController: _input,
      adapter: widget.voiceComposerAdapter ?? createVoiceComposerAdapter(),
    )..addListener(_onVoiceComposerChanged);
    _voiceComposerBound = true;
    _input.addListener(_onDraftEdit);
    // Validated deep-link prefill: one-shot, never sent — it only populates
    // the composer, which the user still edits before anything is sent. It
    // goes after the chat's unsent draft, never over it.
    final initial = chat.consumeInitialText();
    if (initial != null) unawaited(_applyLinkPrefill(initial));
    final shared = widget.initialSharedPayload;
    if (_cv2Plan(
              () => rust_cv.cv2SharedIntake(
                sharedPresent: shared != null,
                filesNonempty: shared != null && shared.files.isNotEmpty,
              ),
              1,
            ) ==
            1 &&
        shared != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_receiveSharedFiles(shared));
      });
    }
    chat.addListener(_onChat);
    _wasRunning = chat.running;
    _lastBreakdownRuntimeId = chat.runtimeId;
    _observeChatUsage();
    // Opening a chat never reads the reply already at its bottom; one that
    // completes while the chat is open (even a turn running now) is read.
    _autoReadTurnSeen = chat.running;
    _markBottomReplySpoken();
    unawaited(
      loadStatusLayout().then((layout) {
        if (!mounted) return;
        setState(() => _status = layout);
        unawaited(_loadBreakdown());
      }),
    );
    _syncBreakdownPolling();
    final gateway = chat.gateway;
    final scopeKey = '${gateway.connection.id}::${gateway.profile ?? ''}';
    _readAloud =
        (widget.readAloudFactory ??
        () {
          return NgReadAloud(
            directSpeakerFactory: (fallback) => ClientDirectVoiceReplySpeaker(
              store: VoiceClientRuntime.storeFor(
                gateway.connection,
                connectionId: gateway.connection.id,
                profile: gateway.profile,
              ),
              scopeKey: scopeKey,
              fallback: fallback,
            ),
          );
        })();
    _readAloud.addListener(_onReadAloud);
    _bindWake();
    _readAloud.onUnavailable = () {
      if (mounted) {
        ngToast(context, ngL.read_aloud_is_unavailable_on_this_device);
      }
    };
    _input.addListener(
      () => setState(() {
        _imageDraftRevision++;
      }),
    );
    _scroll.addListener(() {
      if (_cv2Plan(
            () => rust_cv.cv2ScrollReset(
              hasClients: _scroll.hasClients,
              directionIdle:
                  _scroll.hasClients &&
                  _scroll.position.userScrollDirection == ScrollDirection.idle,
            ),
            1,
          ) ==
          1) {
        _autoPages = 0;
      }
      _maybeLoadOlder();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_cv2Plan(
            () => rust_cv.cv2TickerRefresh(
              running: chat.running,
              mounted: mounted,
            ),
            1,
          ) ==
          1) {
        setState(() {});
      }
    });
    _bindLiveEngine();
    // A wake word routed here (a fresh chat, or this profile after a
    // switch) starts its voice once this view is showing.
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeTakeWakeVoice());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ModalRoute makes this depend on visibility. As Classic's _revokeVoice:
    // once another route covers the chat (a pushed page, a sheet, a dialog,
    // a menu), it may not keep a live microphone behind it.
    if (ModalRoute.isCurrentOf(context) == false) {
      try {
        _teardownLiveVoice('routeChanged');
      } finally {
        _cancelDictation();
      }
    }
  }

  @override
  void didUpdateWidget(covariant NgChatView old) {
    super.didUpdateWidget(old);
    if (old.chat != chat) {
      _showSessionFiles = false;
      _preview.close();
      _imageDraftRevision++;
      final recovered = _drafts.where(PreparedImageStore.isRestored).toList();
      if (recovered.isNotEmpty) {
        _drafts.removeWhere(PreparedImageStore.isRestored);
        _input.clear();
        unawaited(old.chat.attachmentService.removeAll(recovered));
      }
      old.chat.removeListener(_onChat);
      _checkpoint?.cancel();
      unawaited(_draftWriter.close());
      _hydrating = true;
      _input.clear();
      _hydrating = false;
      _promptRecall.editorChanged();
      _openDraft();
      chat.addListener(_onChat);
      _mentionNames = const [];
      _mentionNamesRequested = false;
      _mentionLoadAttempts = 0;
      _breakdownPollTimer?.cancel();
      _breakdownPollTimer = null;
      _breakdownGeneration++;
      _breakdownActiveRequest++;
      _breakdownInFlight = false;
      _breakdownRefreshPending = false;
      _breakdownConsecutiveErrors = 0;
      _breakdown = null;
      _breakdownLoading = false;
      _wasRunning = chat.running;
      _lastBreakdownRuntimeId = chat.runtimeId;
      _contextReadingSeq = 0;
      _usageContextSeq = 0;
      _breakdownContextSeq = 0;
      _lastObservedUsage = null;
      _observeChatUsage();
      unawaited(
        Future<void>.microtask(() {
          if (!mounted) return;
          unawaited(_loadBreakdown());
          _syncBreakdownPolling();
        }),
      );
      // A reply being read belongs to the chat we left.
      unawaited(_readAloud.stop());
      // Switching to a chat never reads the reply already at its bottom.
      _autoReadServed.clear();
      _autoReadTurnSeen = chat.running;
      _markBottomReplySpoken();
      _bindWake();
      _cancelDictation();
      _disposeLiveEngine();
      _bindLiveEngine();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _maybeTakeWakeVoice(),
      );
    } else {
      if (old.wakeController != widget.wakeController) {
        _bindWake();
      }
      if (old.voiceModeController != widget.voiceModeController ||
          old.voiceLiveEngineFactory != widget.voiceLiveEngineFactory) {
        _disposeLiveEngine();
        _bindLiveEngine();
      }
    }
  }

  void _bindLiveEngine() {
    _disposeLiveEngine();
    final mode = _voiceMode;
    _boundVoiceMode = mode;
    mode.addListener(_onLiveEngineChanged);
    if (_cv2Plan(
          () => rust_cv.cv2VoiceModeRefresh(
            controllerPresent: widget.voiceModeController != null,
            connected: chat.gateway.state.isConnected,
          ),
          1,
        ) ==
        1) {
      unawaited(mode.refresh());
    }
    final transport = mode.transport;
    final engine =
        widget.voiceLiveEngineFactory?.call(transport) ??
        VoiceLiveEngine(
          transport: transport,
          connectionId: chat.gateway.connection.id,
        );
    engine.onDelegation = _onLiveDelegation;
    engine.onError = (message) {
      if (!mounted) return;
      ngToast(context, message);
    };
    engine.onClosed = (reason) {
      if (!mounted) return;
      // The session ended under us (connection lost, closed by the service):
      // drop the turn it was feeding and say why.
      _stopLiveReplyFeed();
      _syncWakeVoicePause();
      setState(() {});
      final notice = voiceLiveEndedNotice(context, reason);
      if (notice != null) ngToast(context, notice);
    };
    engine.onStopWord = () {
      if (!mounted) return;
      _syncWakeVoicePause();
      setState(() {});
    };
    engine.addListener(_onLiveEngineChanged);
    _liveEngine = engine;
  }

  void _disposeLiveEngine() {
    _stopLiveReplyFeed();
    _boundVoiceMode?.removeListener(_onLiveEngineChanged);
    _boundVoiceMode = null;
    final engine = _liveEngine;
    _liveEngine = null;
    if (engine != null) {
      engine.removeListener(_onLiveEngineChanged);
      engine.dispose();
    }
  }

  void _startLiveReplyFeed() {
    _liveReplyTimer?.cancel();
    _liveReplyTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      _feedNextGenLiveReply();
    });
  }

  void _stopLiveReplyFeed() {
    _liveReplyTimer?.cancel();
    _liveReplyTimer = null;
    _liveDelegationId = null;
    _livePriorItemCount = 0;
    _liveTurnObserved = false;
    _liveSubmittedAt = null;
  }

  void _feedNextGenLiveReply() {
    final engine = _liveEngine;
    final delegationId = _liveDelegationId;
    final guardPlan = _cvCode(
      () => rust_cv.cvLiveFeedPlan(
        enginePresent: engine != null,
        engineActiveGuarded: engine != null && engine.active,
        delegationPresent: delegationId != null,
        running: chat.running,
        replyNonempty: false,
        runningToolGuarded: false,
      ),
      5,
    );
    if (guardPlan == 0) return;

    final start = _livePriorItemCount.clamp(0, chat.items.length);
    final parts = <String>[];
    String? runningTool;
    for (var i = start; i < chat.items.length; i++) {
      final item = chat.items[i];
      if (item is! NgAssistantItem) continue;
      if (!item.isEmpty) {
        if (!_ngSilentSpeechSuppressed(item)) {
          parts.add(item.text.trim());
        }
        _autoReadServed.add(item.key);
      }
      if (chat.running) {
        for (final tool in item.tools.reversed) {
          if (_cv2Plan(
                () => rust_cv.cv2RunningToolPick(
                  running: tool.running,
                  nameTrimNonempty: tool.name.trim().isNotEmpty,
                ),
                1,
              ) ==
              1) {
            runningTool = tool.name.trim();
            break;
          }
        }
      }
    }
    final turnReply = parts.where((p) => p.isNotEmpty).join('\n\n');

    final feedPlan = _cvCode(
      () => rust_cv.cvLiveFeedPlan(
        enginePresent: engine != null,
        engineActiveGuarded: engine != null && engine.active,
        delegationPresent: delegationId != null,
        running: chat.running,
        replyNonempty: turnReply.isNotEmpty,
        runningToolGuarded: chat.running && runningTool != null,
      ),
      5,
    );
    if (feedPlan == 0) return;
    if (feedPlan == 1 || feedPlan == 2 || feedPlan == 3) {
      _liveTurnObserved = true;
      if (feedPlan == 1) {
        engine!.think(
          context.sharedL10n.release_chat_live_working(runningTool!),
          delegationId: delegationId,
        );
      }
      if (turnReply.isNotEmpty) {
        try {
          engine!.speak(turnReply, delegationId: delegationId);
        } on SpeechTextPlanError {
          _stopLiveReplyFeed();
          engine!.settle();
          rethrow;
        }
      }
      return;
    }

    if (feedPlan == 4) {
      _liveTurnObserved = true;
      try {
        engine!.speak(turnReply, delegationId: delegationId, flush: true);
      } on SpeechTextPlanError {
        _stopLiveReplyFeed();
        engine!.settle();
        rethrow;
      }
      _stopLiveReplyFeed();
      engine.settle();
      return;
    }

    final submittedAt = _liveSubmittedAt;
    final graceExpired =
        submittedAt != null &&
        DateTime.now().difference(submittedAt) > const Duration(seconds: 15);
    final settlePlan = _cvCode(
      () => rust_cv.cvLiveReplySettlePlan(
        turnObserved: _liveTurnObserved,
        graceExpired: graceExpired,
        spokenCursor: engine!.spokenCursor,
      ),
      2,
    );
    if (settlePlan != 0) {
      if (settlePlan == 2) {
        engine!.think(
          context.sharedL10n.release_chat_live_finished_without_spoken_result,
          delegationId: delegationId,
        );
      }
      _stopLiveReplyFeed();
      engine!.settle();
    }
  }

  /// Ends the live session at once, with no wait for the vendor: this chat is
  /// in the background, hidden or covered, so it may not keep a microphone.
  /// The engine stays bound; Start opens a new session when the chat is back.
  void _teardownLiveVoice(String reason) {
    _liveTeardowns++;
    _stopLiveReplyFeed();
    final engine = _liveEngine;
    final int stopPlan;
    try {
      stopPlan = _cv2Plan(
        () => rust_cv.cv2LiveStopGate(
          enginePresent: engine != null,
          engaged: engine != null && engine.engaged,
        ),
        1,
      );
    } catch (_) {
      // Fence: a plan throw must not leave the microphone live; stop the
      // engine first, then let the contract breach surface.
      if (engine != null) unawaited(engine.stopNow(reason));
      rethrow;
    }
    if (stopPlan == 1 || engine == null) {
      return;
    }
    unawaited(engine.stopNow(reason));
  }

  void _onLiveEngineChanged() {
    if (!mounted) return;
    _syncWakeVoicePause();
    setState(() {});
  }

  List<Map<String, dynamic>> _seedLiveHistory() {
    final turns = <({String role, String text})>[];
    for (final item in chat.items) {
      if (item is NgUserItem && item.failure == null) {
        final text = (item.sentText ?? item.text).trim();
        if (text.isNotEmpty) turns.add((role: 'user', text: text));
      } else if (item is NgAssistantItem && !item.isEmpty) {
        final text = item.text.trim();
        if (text.isNotEmpty && !_ngSilentSpeechSuppressed(item)) {
          turns.add((role: 'assistant', text: text));
        }
      }
    }
    return toLiveHistory(turns);
  }

  Future<void> _startVoiceConversation() async {
    if (isParkedAutomotive) return;
    final mode = _voiceMode;
    // One status read per start: a read made here to choose the engine is
    // handed to it; with a cached status the engine reads a fresh one.
    GptLiveStatus? fresh;
    if (!mode.hasStatus) {
      fresh = await mode.refresh();
    }
    if (!mounted) return;
    if (mode.selectedMode == 'gpt-live') {
      // A background teardown nulls the engine; rebind on demand so the
      // start button still opens a live conversation after app resume.
      if (_liveEngine == null) _bindLiveEngine();
      final engine = _liveEngine;
      if (mode.liveAvailable && engine != null) {
        _cancelDictation();
        await _wake.pauseForVoice();
        if (!mounted) return;
        final teardowns = _liveTeardowns;
        final started = await engine.start(
          history: _seedLiveHistory(),
          status: fresh,
        );
        if (started && mounted) {
          _syncWakeVoicePause();
          setState(() {});
          return;
        }
        if (!mounted) return;
        // Cancelled by a teardown (background, hidden or covered chat), not
        // refused by the host: no fallback, and no other microphone path.
        final int teardownPlan;
        try {
          teardownPlan = _cv2Plan(
            () => rust_cv.cv2LiveTeardownDrop(
              teardowns: teardowns,
              liveTeardowns: _liveTeardowns,
              engineSame: identical(engine, _liveEngine),
            ),
            1,
          );
        } catch (_) {
          // Fence: wake-voice pause state must resync even when the plan
          // throws, then the breach surfaces instead of a fallback chain.
          _syncWakeVoicePause();
          rethrow;
        }
        if (teardownPlan == 1) {
          _syncWakeVoicePause();
          return;
        }
      }
      final reason =
          mode.unavailableReason ??
          engine?.reason ??
          ngL.voice_engine_live_needs_key;
      ngToast(context, ngL.voice_engine_fallback_chained(reason));
    }
    if (!_listening) {
      await _toggleDictation();
    }
  }

  Future<void> _stopLiveVoice() async {
    _stopLiveReplyFeed();
    final engine = _liveEngine;
    if (engine == null) return;
    await engine.stop();
    if (!mounted) return;
    _syncWakeVoicePause();
    setState(() {});
  }

  void _toggleLiveMute() {
    final engine = _liveEngine;
    if (engine == null || !engine.active) return;
    engine.setMuted(!engine.muted);
  }

  void _interruptLiveVoice() {
    if (chat.running) {
      unawaited(chat.stop());
    }
    _liveEngine?.stopTurn();
  }

  void _onLiveDelegation(String id, Map<String, String> prompt) {
    final engine = _liveEngine;
    if (engine == null || !engine.active) return;
    final utterance = (prompt['prompt'] ?? '').trim();
    final voiceContext = (prompt['context'] ?? '').trim();
    if (utterance.isEmpty) return;
    if (isVoiceStopCommand(utterance)) {
      unawaited(_stopLiveVoice());
      return;
    }
    // Capture owner identity BEFORE any await so a late event for a switched,
    // closed or re-scoped chat never lands in another session.
    final ownerChat = chat;
    final ownerEngine = engine;
    final ownerEpoch = engine.startEpoch;
    final ownerConnectionId = ownerChat.gateway.connection.id;
    final ownerProfile = ownerChat.gateway.profile;
    final ownerAccountEpoch = ConnectionMutationBarrier.capture(
      ownerConnectionId,
    );

    bool stillOwned() => _cvBool(
      () => rust_cv.cvLiveDelegationOwned(
        mounted: mounted,
        sameChat: identical(chat, ownerChat),
        sameEngine: identical(_liveEngine, ownerEngine),
        engineActive: ownerEngine.active,
        epochEqual: ownerEngine.startEpoch == ownerEpoch,
        connectionEqual: ownerChat.gateway.connection.id == ownerConnectionId,
        profileEqual: ownerChat.gateway.profile == ownerProfile,
        barrierCurrent: ConnectionMutationBarrier.isCurrent(
          ownerConnectionId,
          ownerAccountEpoch,
        ),
      ),
    );

    unawaited(
      _submitNextGenLiveDelegation(
        delegationId: id,
        utterance: utterance,
        voiceContext: voiceContext,
        ownerChat: ownerChat,
        ownerEngine: ownerEngine,
        stillOwned: stillOwned,
      ),
    );
  }

  Future<void> _submitNextGenLiveDelegation({
    required String delegationId,
    required String utterance,
    required String voiceContext,
    required NgChatController ownerChat,
    required VoiceLiveEngine ownerEngine,
    required bool Function() stillOwned,
  }) async {
    if (!stillOwned()) return;
    final l10n = context.sharedL10n;
    if (ownerChat.running) {
      try {
        await ownerChat.stop(parkLocalQueue: false);
      } catch (_) {}
      for (var i = 0; i < 30 && stillOwned() && ownerChat.running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (!stillOwned()) return;
    _liveDelegationId = delegationId;
    _livePriorItemCount = ownerChat.items.length;
    _liveTurnObserved = false;
    _liveSubmittedAt = DateTime.now();
    _startLiveReplyFeed();
    var sent = false;
    try {
      sent = await ownerChat.send(
        utterance,
        promptParams: <String, Object>{
          'surface': 'voice-live',
          if (voiceContext.isNotEmpty) 'voice_context': voiceContext,
        },
      );
    } catch (_) {
      sent = false;
    }
    if (!sent && stillOwned() && _liveDelegationId == delegationId) {
      _stopLiveReplyFeed();
      ownerEngine.speak(
        l10n.release_chat_live_request_unreachable,
        delegationId: delegationId,
        flush: true,
      );
      ownerEngine.settle();
    } else if (stillOwned()) {
      _feedNextGenLiveReply();
    }
  }

  void _onReadAloud() {
    if (!mounted) return;
    // Classic settles dictation before reading a reply aloud; do not let
    // the mic keep listening to the engine's own playback.
    final readAloudPlan = _cvCode(
      () => rust_cv.cvReadAloudDictationPlan(
        reading: _readAloud.readingKey != null,
        listening: _voiceComposer.listening,
        starting: _voiceComposer.starting,
        startingDictation: _startingDictation,
        paused: _voiceComposer.paused,
      ),
      4,
    );
    if (readAloudPlan == 1 || readAloudPlan == 2 || readAloudPlan == 4) {
      _dictationIntent++;
      if (readAloudPlan == 1) {
        unawaited(_voiceComposer.stop());
      } else if (readAloudPlan == 2) {
        unawaited(_voiceComposer.cancel());
      }
    } else if (readAloudPlan == 3) {
      _voiceComposer.clearPaused();
    }
    _syncWakeVoicePause();
    setState(() {});
  }

  void _onChat() {
    if (!mounted) return;
    _wake.bindSessionId(chat.storedId ?? chat.runtimeId);
    // A link for this already-open chat (main page offers it here).
    final offered = chat.consumeInitialText();
    if (offered != null) unawaited(_applyLinkPrefill(offered));
    if (_cv2Plan(
          () => rust_cv.cv2CompanionUnread(
            leftDuringTurn: _companionLeftDuringTurn,
            running: chat.running,
          ),
          1,
        ) ==
        1) {
      _companionLeftDuringTurn = false;
      _companionUnread = true;
    }
    // A retry or history reload can remove the reply being read; do not
    // keep speaking a row that no longer has a Stop affordance.
    final reading = _readAloud.readingKey;
    if (_cv2Plan(
          () => rust_cv.cv2ReadAloudStop(
            readingPresent: reading != null,
            keyPresent:
                reading != null &&
                chat.items.any((item) => item.key == reading),
          ),
          1,
        ) ==
        1) {
      unawaited(_readAloud.stop());
    }
    _feedNextGenLiveReply();
    _maybeAutoReadReply();
    _observeChatUsage();
    // Each finished turn changes the context: read the breakdown again.
    final wasRunningBeforeTransition = _wasRunning;
    _wasRunning = chat.running;
    final runtimeId = chat.runtimeId;
    final runtimeBound =
        runtimeId != null && runtimeId != _lastBreakdownRuntimeId;
    if (runtimeId != _lastBreakdownRuntimeId) {
      _lastBreakdownRuntimeId = runtimeId;
    }
    final transitionSteps = _cvCode(
      () => rust_cv.cvBreakdownTransitionSteps(
        wasRunning: wasRunningBeforeTransition,
        running: chat.running,
        runtimeBound: runtimeBound,
      ),
      15,
    );
    if (transitionSteps & 1 != 0) {
      _breakdownConsecutiveErrors = 0;
      _syncBreakdownPolling();
    } else if (transitionSteps & 2 != 0) {
      _breakdownPollTimer?.cancel();
      _breakdownPollTimer = null;
      unawaited(_loadBreakdown(refreshAfterInFlight: true));
    } else if (transitionSteps & 4 != 0) {
      _syncBreakdownPolling();
    }
    if (transitionSteps & 8 != 0) {
      unawaited(_loadBreakdown());
    }
    setState(() {});
  }

  /// Replies auto-read has dealt with: read once, or already at the bottom
  /// when the chat was opened or switched to. Item keys restart in every
  /// chat controller, so a switch starts a fresh set.
  final Set<String> _autoReadServed = <String>{};

  /// A turn of this chat was seen running while it was open. Only the reply
  /// that ends such a turn is read: as Desktop (use-auto-speak-replies), a
  /// reply that was already there (opening the chat, switching to it, a
  /// history reload) is marked spoken, never read.
  bool _autoReadTurnSeen = false;

  /// Marks the reply now at the bottom as spoken, without reading it.
  void _markBottomReplySpoken() {
    final last = chat.items.isEmpty ? null : chat.items.last;
    if (last is NgAssistantItem) _autoReadServed.add(last.key);
  }

  /// Auto-reads the reply that completes a turn while this chat is open,
  /// once.
  void _maybeAutoReadReply() {
    if (chat.running) {
      _autoReadTurnSeen = true;
      return;
    }
    if (chat.items.isEmpty) return;
    final last = chat.items.last;
    if (last is! NgAssistantItem || last.isEmpty) return;
    if (_ngSilentSpeechSuppressed(last)) {
      // A [SILENT] reply is never read aloud; mark it served so a later
      // rebuild cannot resurrect it as an unread reply.
      _autoReadTurnSeen = false;
      _autoReadServed.add(last.key);
      return;
    }
    final completedHere = _autoReadTurnSeen;
    _autoReadTurnSeen = false;
    if (!completedHere) {
      _autoReadServed.add(last.key);
      return;
    }
    final text = last.text.trim();
    final autoReadPlan = _cvCode(
      () => rust_cv.cvAutoReadPlan(
        liveActive: _liveEngine?.active == true,
        autoEnabled: autoSpeakRepliesEnabled.value,
        alreadyServed: _autoReadServed.contains(last.key),
        textTrimEmpty: text.isEmpty,
      ),
      2,
    );
    if (autoReadPlan == 0) return;
    _autoReadServed.add(last.key);
    if (autoReadPlan == 1) return;
    unawaited(_readAloud.read(last.key, text));
  }

  bool _wasRunning = false;

  /// Applies and keeps the person's status bar choice.
  void _setStatus(StatusBarLayout layout) {
    final turnedOn =
        !_status.visible('context-usage') && layout.visible('context-usage');
    setState(() => _status = layout);
    unawaited(saveStatusLayout(layout));
    if (turnedOn) unawaited(_loadBreakdown());
  }

  Future<void> _openStatusSheet() => showComposerStatusSheet(
    context: context,
    layout: _status,
    usage: _usageReading,
    breakdown: _breakdown,
    runningSinceMs: _runningSinceMs,
    sessionSinceMs: null,
    onLayout: _setStatus,
  );

  UsageReading get _usageReading => UsageReading(
    cacheHitPct: chat.usage?.cacheHitPct,
    avgTps: chat.usage?.avgTps,
    contextUsed: chat.usage?.contextUsed,
    contextMax: chat.usage?.contextMax,
    contextPercent: chat.usage?.contextPercent,
    estimated: chat.usage?.contextEstimated ?? false,
    compressions: chat.usage?.compressions,
  );

  void _observeChatUsage() {
    final current = chat.usage;
    final identicalCurrent = identical(current, _lastObservedUsage);
    final plan = _cvCode(
      () => rust_cv.cvObserveUsagePlan(
        identicalCurrent: identicalCurrent,
        percentPresentGuarded:
            !identicalCurrent && contextUsagePercent(_usageReading) != null,
      ),
      2,
    );
    if (plan == 0) return;
    _lastObservedUsage = current;
    if (plan == 2) {
      _usageContextSeq = ++_contextReadingSeq;
    }
  }

  Object _breakdownScope(NgChatController owner) =>
      owner.gateway.socket ?? owner.gateway;

  void _syncBreakdownPolling() {
    final owner = chat;
    if (_cvBool(
      () => rust_cv.cvBreakdownPollingStopped(
        mounted: mounted,
        running: owner.running,
        runtimePresent: owner.runtimeId != null,
        unsupported: isContextBreakdownUnsupported(_breakdownScope(owner)),
        consecutiveErrors: _breakdownConsecutiveErrors,
        maxErrors: _maxBreakdownPollErrors,
      ),
    )) {
      _breakdownPollTimer?.cancel();
      _breakdownPollTimer = null;
      return;
    }
    _breakdownPollTimer ??= Timer.periodic(_breakdownPollInterval, (_) {
      final current = chat;
      if (_cvBool(
        () => rust_cv.cvBreakdownPollingStopped(
          mounted: mounted,
          running: current.running,
          runtimePresent: current.runtimeId != null,
          unsupported: isContextBreakdownUnsupported(_breakdownScope(current)),
          consecutiveErrors: _breakdownConsecutiveErrors,
          maxErrors: _maxBreakdownPollErrors,
        ),
      )) {
        _breakdownPollTimer?.cancel();
        _breakdownPollTimer = null;
        return;
      }
      unawaited(_loadBreakdown(fromPoll: true));
    });
  }

  int? get _runningSinceMs => chat.running && chat.turnStartedAt != null
      ? chat.turnStartedAt!.millisecondsSinceEpoch
      : null;

  /// The transcript is reversed, so its top is the scroll's far end: fetch
  /// the page before when the reader gets near it.
  void _maybeLoadOlder({bool auto = false}) {
    final plan = _cvCode(
      () => rust_cv.cvLoadOlderPlan(
        hasClients: _scroll.hasClients,
        hasOlder: chat.hasOlder,
        loadingOlder: chat.loadingOlder,
        nearTop: _scroll.hasClients && _scroll.position.extentAfter < 800,
        auto: auto,
        autoPages: _autoPages,
      ),
      2,
    );
    if (plan == 0) return;
    if (plan == 2) {
      // Pages of tool rows can add little to show: fetch a few on our own
      // to fill the screen, then wait for the reader to scroll.
      _autoPages++;
    }
    unawaited(chat.loadOlder());
  }

  /// Older pages fetched since the reader last scrolled.
  int _autoPages = 0;

  @override
  void dispose() {
    if (identical(_wake.onWakeDetected, _onWakeDetected)) {
      _wake.onWakeDetected = null;
    }
    _wake.setPausedForVoice(false);
    WidgetsBinding.instance.removeObserver(this);
    CompanionDraft.pending.removeListener(_applyCompanionDraft);
    chat.removeListener(_onChat);
    _checkpoint?.cancel();
    unawaited(_draftWriter.close());
    _readAloud.removeListener(_onReadAloud);
    _readAloud.dispose();
    _breakdownPollTimer?.cancel();
    _breakdownPollTimer = null;
    _ticker?.cancel();
    _dictationIntent++;
    _voiceComposerBound = false;
    _voiceComposer
      ..removeListener(_onVoiceComposerChanged)
      ..dispose();
    _input.dispose();
    _slashCatalog.dispose();
    _focus.dispose();
    _scroll.dispose();
    _disposeLiveEngine();
    // Unsent picks only live in the app cache.
    if (_drafts.isNotEmpty) {
      unawaited(chat.attachmentService.removeAll(List.of(_drafts)));
    }
    super.dispose();
  }

  void _applyCompanionDraft() {
    if (!mounted) return;
    CompanionDraft.applyTo(_input);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _wake.setAppForeground(state == AppLifecycleState.resumed);
    if (state != AppLifecycleState.resumed) {
      _checkpoint?.cancel();
      unawaited(_draftWriter.flush());
    }
    final int lifecyclePlan;
    try {
      lifecyclePlan = _cvCode(
        () => rust_cv.cvLifecyclePlan(
          paused: state == AppLifecycleState.paused,
          hidden: state == AppLifecycleState.hidden,
          detached: state == AppLifecycleState.detached,
          resumed: state == AppLifecycleState.resumed,
          leftDuringTurn: _companionLeftDuringTurn,
          running: chat.running,
          mounted: mounted,
        ),
        2,
      );
    } on _CvPlanError {
      // Fence: a plan throw on a real background must not skip the
      // mandatory live-voice teardown; clean up, then fail loud.
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.detached) {
        try {
          _teardownLiveVoice('background');
        } finally {
          _cancelDictation();
          if (chat.running) _companionLeftDuringTurn = true;
        }
      }
      rethrow;
    }
    if (lifecyclePlan == 1) {
      // The live session is tied to the foreground screen: close the peer
      // and stop the tracks on a real background. `inactive` alone is not
      // one: the OS microphone prompt on first use puts the app there while
      // the session it is granting is still starting.
      try {
        _teardownLiveVoice('background');
      } finally {
        _cancelDictation();
        if (chat.running) _companionLeftDuringTurn = true;
      }
    } else if (lifecyclePlan == 2) {
      setState(() {
        _companionLeftDuringTurn = false;
        _companionUnread = true;
      });
    }
  }

  int get _slotsLeft => maxRemoteAttachmentDrafts - _drafts.length;

  Future<void> _receiveSharedFiles(AndroidSharePayload payload) async {
    final owner = chat;
    // Pre-validate every plan before any state change (fence).
    for (final file in payload.files) {
      file.isImage;
    }
    setState(() => _preparing = true);
    final errors = <String>[];
    try {
      for (final file in payload.files) {
        if (!mounted || !identical(owner, chat)) break;
        final error = await _queueDraft(
          owner: owner,
          () => file.isImage
              ? owner.attachmentService.prepareImage(
                  sourcePath: file.path,
                  displayName: file.name,
                  existingDrafts: List.of(_drafts),
                  mode: AttachmentDraftMode.remoteGateway,
                  maxTotalBytes: maxNextGenAttachmentDraftBytes,
                )
              : owner.attachmentService.prepareGenericFile(
                  sourcePath: file.path,
                  displayName: file.name,
                  mediaType: file.mediaType,
                  existingDrafts: List.of(_drafts),
                  maxFileBytes: maxNextGenAttachmentBytes,
                  maxTotalBytes: maxNextGenAttachmentDraftBytes,
                ),
        );
        if (error != null) errors.add(error);
      }
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
    if (_cv2Plan(
              () => rust_cv.cv2SharedToastJoin(
                mounted: mounted,
                errorCount: errors.length,
              ),
              1,
            ) ==
            1 &&
        mounted) {
      ngToast(context, errors.join('\n'));
    }
  }

  Future<void> _attach() async {
    // The chat this intake starts in owns its drafts (see [_queueDraft]).
    final owner = chat;
    final offerCapture = await screenCaptureOffered(widget.screenCapture);
    if (!mounted) return;
    _imageDraftRevision++;
    final c = NgColors.of(context);
    final choice = await showNgSheet<String>(
      context,
      // Scrolls: at large text on a small phone the rows outgrow the sheet.
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_library_outlined, color: c.text2),
                title: Text(ngL.ng_photos),
                onTap: () => Navigator.pop(context, 'photos'),
              ),
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: c.text2),
                title: Text(ngL.ng_camera),
                onTap: () => Navigator.pop(context, 'camera'),
              ),
              ListTile(
                leading: Icon(Icons.attach_file, color: c.text2),
                title: Text(ngL.ng_files),
                onTap: () => Navigator.pop(context, 'files'),
              ),
              if (offerCapture)
                ListTile(
                  key: const Key('ng-attach-capture-screen'),
                  leading: Icon(
                    Icons.screenshot_monitor_outlined,
                    color: c.text2,
                  ),
                  title: Text(ngL.capture_screen_action),
                  subtitle: Text(ngL.capture_screen_help),
                  onTap: () => Navigator.pop(context, 'screen'),
                ),
              ListTile(
                leading: Icon(Icons.notes_outlined, color: c.text2),
                title: Text(context.sharedL10n.composer_snippets),
                onTap: () => Navigator.pop(context, 'snippets'),
              ),
              ListTile(
                key: const ValueKey('ng-composer-status'),
                leading: Icon(Icons.tune, color: c.text2),
                title: Text(context.sharedL10n.composer_status),
                onTap: () => Navigator.pop(context, 'status'),
              ),
            ],
          ),
        ),
      ),
    );
    if (_cv2Plan(
              () => rust_cv.cv2AttachChoiceDrop(
                choicePresent: choice != null,
                mounted: mounted,
              ),
              1,
            ) ==
            1 ||
        !mounted) {
      return;
    }
    if (choice == 'snippets') {
      await showPromptSnippets(context: context, editor: _input);
      return;
    }
    if (choice == 'status') {
      await _openStatusSheet();
      return;
    }
    if (choice == 'screen') {
      await _captureScreen();
      return;
    }
    if (_slotsLeft <= 0) {
      ngToast(
        context,
        ngL.ng_you_can_attach_up_to_files(maxRemoteAttachmentDrafts),
      );
      return;
    }
    setState(() => _preparing = true);
    final errors = <String>[];
    // Fence: a throw from _queueDraft (its prepare errors already return
    // as String, so a throw is a plan throw) or a slots-recheck plan
    // throw is captured, breaks the loop, and is rethrown after the
    // finally below, before the error toast, so the catch-all never
    // swallows it as a file-prepare error.
    Object? planError;
    StackTrace? planStack;
    try {
      switch (choice) {
        case 'photos' || 'camera':
          final images = choice == 'camera'
              ? [
                  ?await _imagePicker.pickImage(
                    source: ImageSource.camera,
                    imageQuality: 75,
                    maxWidth: 1600,
                    maxHeight: 1600,
                  ),
                ]
              : await _imagePicker.pickMultiImage(
                  imageQuality: 75,
                  maxWidth: 1600,
                  maxHeight: 1600,
                );
          for (final image in images) {
            final String? error;
            try {
              error = await _queueDraft(
                owner: owner,
                () => owner.attachmentService.prepareImage(
                  sourcePath: image.path,
                  displayName: image.name,
                  existingDrafts: List.of(_drafts),
                  mode: AttachmentDraftMode.remoteGateway,
                  maxTotalBytes: maxNextGenAttachmentDraftBytes,
                ),
              );
            } catch (e, s) {
              planError = e;
              planStack = s;
              break;
            }
            if (error != null) errors.add(error);
            final int slotsPlan;
            try {
              slotsPlan = _cv2Plan(
                () => rust_cv.cv2ImageSlotsRecheck(
                  slotsLeft: _slotsLeft,
                  mounted: mounted,
                ),
                1,
              );
            } catch (e, s) {
              planError = e;
              planStack = s;
              break;
            }
            if (slotsPlan == 1) {
              break;
            }
          }
        case 'files':
          final result = await FilePicker.pickFiles(
            type: FileType.any,
            allowMultiple: true,
            withData: false,
          );
          for (final file in result?.files ?? const <PlatformFile>[]) {
            final path = file.path;
            if (path == null) {
              errors.add(ngL.ng_couldn_t_read(file.name));
              continue;
            }
            final String? error;
            try {
              error = await _queueDraft(
                owner: owner,
                () => owner.attachmentService.prepareGenericFile(
                  sourcePath: path,
                  displayName: file.name,
                  mediaType:
                      attachmentMimeType(
                        (file.extension ?? '').toLowerCase(),
                      ) ??
                      'application/octet-stream',
                  existingDrafts: List.of(_drafts),
                  // Kyllene's limit: files past the inline size stream to
                  // the gateway's upload, which takes up to 100 MB each.
                  maxFileBytes: maxNextGenAttachmentBytes,
                  maxTotalBytes: maxNextGenAttachmentDraftBytes,
                ),
              );
            } catch (e, s) {
              planError = e;
              planStack = s;
              break;
            }
            if (error != null) errors.add(error);
            final int slotsPlan;
            try {
              slotsPlan = _cv2Plan(
                () => rust_cv.cv2FileSlotsRecheck(
                  slotsLeft: _slotsLeft,
                  mounted: mounted,
                ),
                1,
              );
            } catch (e, s) {
              planError = e;
              planStack = s;
              break;
            }
            if (slotsPlan == 1) {
              break;
            }
          }
      }
    } catch (e) {
      errors.add(ngL.ng_couldn_t_prepare_that_file(e));
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
    final attachPlanError = planError;
    if (attachPlanError != null) {
      Error.throwWithStackTrace(attachPlanError, planStack!);
    }
    if (_cv2Plan(
              () => rust_cv.cv2AttachToastFirst(
                errorCount: errors.length,
                mounted: mounted,
              ),
              1,
            ) ==
            1 &&
        mounted) {
      ngToast(context, errors.first);
    }
  }

  /// Adds a screen capture as an image draft. Never sends.
  Future<void> _captureScreen() async {
    if (_slotsLeft <= 0) {
      ngToast(
        context,
        ngL.ng_you_can_attach_up_to_files(maxRemoteAttachmentDrafts),
      );
      return;
    }
    await captureScreenIntoDraft(
      context,
      controller: widget.screenCapture,
      attach: (png, name) async {
        if (!mounted) return;
        setState(() => _preparing = true);
        try {
          final draft = await chat.attachmentService.prepareImage(
            sourcePath: png.path,
            displayName: name,
            existingDrafts: _drafts,
            mode: AttachmentDraftMode.remoteGateway,
            maxTotalBytes: maxNextGenAttachmentDraftBytes,
          );
          if (mounted) setState(() => _drafts.add(draft));
        } on AttachmentDraftException catch (e) {
          if (mounted) ngToast(context, e.message);
        } finally {
          if (mounted) setState(() => _preparing = false);
        }
      },
    );
  }

  Future<void> _removeDraft(AttachmentDraft draft) async {
    setState(() => _drafts.remove(draft));
    await chat.attachmentService.removeCachedFile(draft);
  }

  /// Set while a sent `/command` waits to learn whether the gateway runs it,
  /// so a second tap cannot run it twice.
  bool _decidingCommand = false;

  Future<void> _send() async {
    if (_cvBool(
      () => rust_cv.cvSendBlocked(
        decidingCommand: _decidingCommand,
        listening: _listening,
        startingDictation: _startingDictation,
        composerBound: _voiceComposerBound,
        composerStarting: _voiceComposer.starting,
      ),
    )) {
      return;
    }
    if (_voiceComposerBound) _voiceComposer.clearPaused();
    final l10n = context.sharedL10n;
    final text = _input.text.trim();
    final emptyEnterPlan = _cvCode(
      () => rust_cv.cvEmptyEnterPlan(
        textEmpty: text.isEmpty,
        draftsEmpty: _drafts.isEmpty,
        listening: _listening,
        queuedNonempty: chat.queued.isNotEmpty,
        draftOwnerCurrent: chat.draftOwnerCurrent,
        writerCurrent: _draftWriter.isCurrent,
        running: chat.running,
      ),
      3,
    );
    if (emptyEnterPlan != 0) {
      // Empty Enter delivers the client-held head. While idle it drains;
      // while a turn is running it is send-now (unpark, then interrupt).
      // Nothing queued does not stop the turn — Stop and Esc do that.
      if (emptyEnterPlan == 2) {
        await chat.sendQueuedNow(chat.queued.first);
      } else if (emptyEnterPlan == 3) {
        chat.setLocalQueuePaused(false);
      }
      return;
    }
    // A command runs at once, mid-turn too; with files it is a prompt.
    final command = _drafts.isEmpty ? NgSlashLine.parse(text) : null;
    if (command != null) {
      if (await _runCommand(command, text)) return;
      // Not a command the gateway runs: it goes out as a prompt, exactly as
      // before, provided the draft is still the one that was decided on.
      if (_cv2Plan(
                () => rust_cv.cv2CommandDraftStale(
                  mounted: mounted,
                  trimEqualsText: _input.text.trim() == text,
                ),
                1,
              ) ==
              1 ||
          !mounted) {
        return;
      }
    }
    // A message sent while a setup card waits closes the card with
    // {wrote_instead}; the backend ends the card's turn, so the message
    // waits for that turn to end and runs as the next one, never a steer
    // (Desktop's yieldParkedCardsToMessage).
    final yielded = chat.yieldSetupBeatToMessage();
    final sendTailPlan = _cvCode(
      () => rust_cv.cvSendTailPlan(
        yieldBeat: yielded,
        running: chat.running,
        draftsEmpty: _drafts.isEmpty,
        draftsNonempty: _drafts.isNotEmpty,
        textEmpty: text.isEmpty,
      ),
      4,
    );
    if (sendTailPlan == 0) {
      _input.clear();
      chat.enqueue(text);
      return;
    }
    if (sendTailPlan == 1) {
      // The whole draft against the limits, as Classic checks it before an
      // upload: a refused draft keeps its text and files.
      try {
        chat.attachmentService.validateRemoteDrafts(
          _drafts,
          maxFileBytes: maxNextGenAttachmentBytes,
          maxTotalBytes: maxNextGenAttachmentDraftBytes,
        );
      } on AttachmentDraftException catch (error) {
        ngToast(context, error.message);
        return;
      }
      final raw = _input.text;
      final drafts = List.of(_drafts);
      _input.clear();
      setState(_drafts.clear);
      // A refused prompt keeps its files on the message for Retry.
      await chat.send(text, attachments: drafts, composerImageText: raw);
      return;
    }
    if (sendTailPlan == 2) return;
    if (sendTailPlan == 3) {
      final source = chat;
      final writer = _draftWriter, revision = writer.revision;
      final stored = source.storedId;
      final choice = await _busyChoice();
      if (_cvBool(
        () => rust_cv.cvBusyChoiceStale(
          mounted: mounted,
          choiceNull: choice == null,
          sameSource: source == chat,
          sameWriter: writer == _draftWriter,
          revisionUnchanged: writer.revision == revision,
          storedUnchanged: stored == source.storedId,
          draftOwnerCurrent: source.draftOwnerCurrent,
        ),
      )) {
        return;
      }
      if (!mounted) return;
      final busyPlan = _cvCode(
        () => rust_cv.cvBusyDispatchPlan(
          choice: switch (choice) {
            'steer' => 0,
            'queue' => 1,
            'stop' => 2,
            _ => 3,
          },
          authority: source.gateway.sessionAuthority,
          storedPresent: stored != null,
          draftsNonempty: _drafts.isNotEmpty,
        ),
        2,
      );
      if (busyPlan == 0) {
        ngToast(context, l10n.ng_release_chat_gateway_queue_requirements);
        return;
      }
      if (busyPlan == 1) {
        _openGatewayQueue(source, stored!);
        return;
      }
      _input.clear();
      switch (choice) {
        case 'steer':
          await chat.steer(text);
        case 'queue':
          chat.enqueue(text);
        case 'stop':
          await chat.stopAndSend(text);
      }
      return;
    }
    _input.clear();
    await chat.send(text);
  }

  /// `/resume`, `/btw`, `/background` and `/handoff`, run the way Desktop
  /// runs them. False when [command] is none of these, or the gateway has
  /// no dedicated method (the ordinary command path then runs it).
  Future<bool> _runDedicated(NgSlashLine command, String text) async {
    final kind = dedicatedSlash(command.name);
    if (kind == null) return false;
    if (kind == DedicatedSlash.resume) {
      await _resume(command.arg.trim(), text);
      return true;
    }
    final owner = chat;
    _input.clear();
    final writer = _draftWriter, cleared = writer.revision;
    final result = await owner.runDedicated(command);
    final resultPlan = _cvCode(
      () => rust_cv.cvDedicatedResultPlan(
        mounted: mounted,
        ownerIdentical: identical(owner, widget.chat),
        resultPresent: result != null,
        writerSameGuarded: result == null && writer == _draftWriter,
        revisionSameGuarded:
            result == null &&
            writer == _draftWriter &&
            writer.revision == cleared,
        inputEmpty: _input.text.isEmpty,
        handoffPresentGuarded: result != null && result.handoffSession != null,
      ),
      4,
    );
    if (resultPlan == 0) return true;
    if (resultPlan == 1) {
      // No dedicated method on this gateway: the ordinary path runs it,
      // provided nobody typed meanwhile.
      _setComposer(text);
      return false;
    }
    if (resultPlan == 3) {
      unawaited(
        _watchHandoff(
          owner,
          result!.card,
          result.handoffSession!,
          command.arg.trim(),
        ),
      );
    }
    return true;
  }

  /// Desktop's resume picker. Cancelling it gives back the typed command.
  Future<void> _resume(String query, String text) async {
    _input.clear();
    final writer = _draftWriter, cleared = writer.revision;
    final loadSessions = widget.loadSessions;
    final picked = await showResumePicker(
      context: context,
      initialQuery: query,
      listAvailable: widget.sessions != null || loadSessions != null,
      load: (_) async => [
        for (final row
            in loadSessions != null
                ? await loadSessions()
                : widget.sessions?.sessions ?? const <Session>[])
          ResumeCandidate(id: row.id, title: row.title, preview: row.preview),
      ],
    );
    final open = widget.onResume;
    final resumePlan = _cvCode(
      () => rust_cv.cvResumeResultPlan(
        mounted: mounted,
        picked: picked != null,
        hasOnResume: open != null,
        writerSame: writer == _draftWriter,
        revisionSameGuarded:
            writer == _draftWriter && writer.revision == cleared,
        inputEmpty: _input.text.isEmpty,
      ),
      3,
    );
    if (resumePlan == 0) return;
    if (!mounted) return;
    if (resumePlan == 1) {
      open!(picked!.id, picked.title);
      return;
    }
    if (resumePlan == 2) {
      chat.showCommandNotice(context.sharedL10n.composer_resume_unavailable);
    }
    // Cancelled (or nowhere to open it): the typed command comes back,
    // unless the user has typed something else since.
    if (writer == _draftWriter &&
        writer.revision == cleared &&
        _input.text.isEmpty) {
      _setComposer(text);
    }
  }

  Future<void> _watchHandoff(
    NgChatController owner,
    NgCommandItem card,
    String sessionId,
    String platform,
  ) async {
    final l10n = context.sharedL10n;
    final outcome = await watchHandoff(
      rpc: (method, params) => owner.gateway.call(method, params),
      sessionId: sessionId,
      timeoutMessage: l10n.composer_handoff_timeout,
      alive: () => mounted && identical(owner, widget.chat),
    );
    switch (outcome.phase) {
      case HandoffPhase.pending:
        return;
      case HandoffPhase.completed:
        owner.settleHandoff(card, l10n.composer_handoff_done(platform));
      case HandoffPhase.failed:
        owner.settleHandoff(
          card,
          outcome.error.isEmpty ? l10n.composer_handoff_failed : outcome.error,
          failed: true,
        );
      case HandoffPhase.timedOut:
        owner.settleHandoff(card, l10n.composer_handoff_timeout, failed: true);
    }
  }

  /// Compress from the failure card: on the live session (a stored chat
  /// attaches first). A failure is shown, never swallowed.
  Future<void> _compressChat() async {
    final owner = chat;
    final shared = context.sharedL10n;
    final id = await owner.liveSessionId();
    if (!mounted) return;
    if (id == null) {
      ngToast(context, shared.composer_command_needs_session);
      return;
    }
    try {
      await owner.gateway.call('session.compress', {
        'session_id': id,
      }, timeout: const Duration(minutes: 2));
      await owner.reloadTranscript();
    } catch (error) {
      if (!mounted) return;
      owner.showCommandNotice(
        ngL.ng_slash_command_failed(
          error is JsonRpcError ? error.message : error.toString(),
        ),
      );
      return;
    }
    if (!mounted) return;
    owner.showCommandNotice(shared.composer_compress_done);
    await _loadBreakdown(refreshAfterInFlight: true);
  }

  Future<void> _switchToSuggested(ModelSuggestion suggestion) async {
    final provider = suggestion.provider ?? chat.provider;
    if (_cv2Plan(
              () => rust_cv.cv2ProviderSheetGate(
                providerPresent: provider != null,
                providerNonempty: provider != null && provider.isNotEmpty,
              ),
              1,
            ) ==
            1 ||
        provider == null) {
      await showNgModelSheet(context, chat);
      return;
    }
    final result = await chat.setModel(
      provider: provider,
      model: suggestion.model,
    );
    if (!mounted) return;
    if (result is NgModelSwitchNeedsConfirmation) {
      final again = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(result.message),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.sharedL10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.sharedL10n.composer_failure_switch_model),
            ),
          ],
        ),
      );
      if (again != true) return;
      final confirmed = await chat.setModel(
        provider: provider,
        model: suggestion.model,
        confirm: true,
      );
      if (!mounted) return;
      if (confirmed is NgModelSwitchFailed) {
        chat.showCommandNotice(confirmed.message);
        return;
      }
      if (confirmed is NgModelSwitchDone) await _retry();
    } else if (result is NgModelSwitchFailed) {
      chat.showCommandNotice(result.message);
    } else if (result is NgModelSwitchDone) {
      // Desktop's switchAndRetry: the failed turn runs again on the model.
      await _retry();
    }
  }

  void _editFailedPrompt() {
    final last = chat.items.whereType<NgUserItem>().lastOrNull;
    final text = last?.sentText ?? last?.text;
    if (_cv2Plan(
              () => rust_cv.cv2EditFailedGate(
                textPresent: text != null,
                trimNonempty: text != null && text.trim().isNotEmpty,
              ),
              1,
            ) ==
            1 ||
        text == null) {
      return;
    }
    _setComposer(text);
  }

  Future<void> _loadBreakdown({
    bool refreshAfterInFlight = false,
    bool fromPoll = false,
  }) async {
    final owner = chat;
    final initialScope = _breakdownScope(owner);
    int breakdownState() =>
        _breakdown == null ? 0 : (_breakdown == ContextReading.empty ? 1 : 2);
    final entryPlan = _cvCode(
      () => rust_cv.cvBreakdownEntryPlan(
        unsupported: isContextBreakdownUnsupported(initialScope),
        runtimePresent: owner.runtimeId != null,
        inFlight: _breakdownInFlight,
        refreshAfterInFlight: refreshAfterInFlight,
        fromPoll: fromPoll,
        breakdownState: breakdownState(),
        loading: _breakdownLoading,
      ),
      5,
    );
    if (entryPlan == 1 || entryPlan == 2) {
      _breakdownPollTimer?.cancel();
      _breakdownPollTimer = null;
      if (entryPlan == 2) {
        setState(() {
          _breakdown = ContextReading.empty;
          _breakdownLoading = false;
        });
      }
      return;
    }
    // Diagnostics observe an attached session; they must never create/resume
    // one or dial a gateway merely because the composer was mounted.
    if (entryPlan == 3 || entryPlan == 4) return;
    if (entryPlan == 5) {
      _breakdownRefreshPending = true;
      return;
    }
    final generation = _breakdownGeneration;
    final requestId = ++_breakdownActiveRequest;
    Object? requestScope;
    _breakdownInFlight = true;
    bool stillCurrent() => _cvBool(
      () => rust_cv.cvBreakdownStillCurrent(
        mounted: mounted,
        generation: generation,
        currentGeneration: _breakdownGeneration,
        identicalOwner: identical(chat, owner),
      ),
    );
    try {
      final id = owner.runtimeId;
      final still = stillCurrent();
      final scope = (still && id != null) ? _breakdownScope(owner) : null;
      final prePlan = _cvCode(
        () => rust_cv.cvBreakdownPreAwaitPlan(
          stillCurrent: still,
          idPresent: id != null,
          unsupportedNow: scope != null && isContextBreakdownUnsupported(scope),
          fromPoll: fromPoll,
          breakdownState: breakdownState(),
          loading: _breakdownLoading,
          usable: _breakdown?.usable ?? false,
        ),
        6,
      );
      if (prePlan == 0 || prePlan == 1) return;
      if (prePlan == 2) {
        setState(() => _breakdown = ContextReading.empty);
        return;
      }
      if (prePlan == 3 || prePlan == 4) {
        _breakdownPollTimer?.cancel();
        _breakdownPollTimer = null;
        if (prePlan == 4) {
          setState(() {
            _breakdown = ContextReading.empty;
            _breakdownLoading = false;
          });
        }
        return;
      }
      if (prePlan == 6) {
        setState(() => _breakdownLoading = true);
      }
      requestScope = scope;
      final result = await owner.gateway.call('session.context_breakdown', {
        'session_id': id,
      });
      final stillAfter = stillCurrent();
      final resultPlan = _cvCode(
        () => rust_cv.cvBreakdownResultPlan(
          stillCurrent: stillAfter,
          scopeSame: stillAfter && identical(scope, _breakdownScope(owner)),
          runtimePresent: owner.runtimeId != null,
          runtimeSame: owner.runtimeId != null && owner.runtimeId == id,
        ),
        2,
      );
      if (resultPlan == 0) return;
      if (resultPlan == 1) {
        // The session re-attached or compressed to a newer runtime id while
        // this read was in flight: discard the stale breakdown and re-read.
        _breakdownRefreshPending = true;
        return;
      }
      _breakdownConsecutiveErrors = 0;
      final parsed = parseContextBreakdown(result);
      if (hasBreakdownContextWindow(parsed)) {
        _breakdownContextSeq = ++_contextReadingSeq;
      }
      setState(() {
        _breakdown = parsed;
        _breakdownLoading = false;
      });
    } catch (error) {
      // CV1 plan throws are contract breaches, never a breakdown load
      // failure to count/toast: fail loud (the finally fence still
      // clears the in-flight flags).
      if (error is _CvPlanError || error is ContextPlanError) rethrow;
      final still = stillCurrent();
      final requestScopePresent = requestScope != null;
      final requestScopeSame =
          requestScopePresent &&
          identical(requestScope, _breakdownScope(owner));
      final errorPlan = _cvCode(
        () => rust_cv.cvBreakdownErrorPlan(
          stillCurrent: still,
          requestScopePresent: requestScopePresent,
          requestScopeSame: requestScopeSame,
          missingMethod:
              still &&
              !(requestScopePresent && !requestScopeSame) &&
              missingRpcMethod(error),
          errorsBefore: _breakdownConsecutiveErrors,
          maxErrors: _maxBreakdownPollErrors,
        ),
        4,
      );
      if (errorPlan == 0) return;
      if (errorPlan == 1) {
        // A response belongs to the socket that issued its request. In
        // particular, an old method-not-found cannot disable a new host.
        _breakdownRefreshPending = true;
        return;
      }
      if (errorPlan == 2) {
        markContextBreakdownUnsupported(requestScope ?? initialScope);
        _breakdownPollTimer?.cancel();
        _breakdownPollTimer = null;
        setState(() {
          _breakdown = ContextReading.empty;
          _breakdownLoading = false;
        });
        return;
      }
      _breakdownConsecutiveErrors++;
      if (errorPlan == 4) {
        _breakdownPollTimer?.cancel();
        _breakdownPollTimer = null;
      }
      setState(() {
        _breakdown ??= ContextReading.empty;
        _breakdownLoading = false;
      });
    } finally {
      final requestActive = requestId == _breakdownActiveRequest;
      try {
        final refreshPending = _breakdownRefreshPending;
        final still = requestActive && stillCurrent();
        final unsupportedGuarded =
            refreshPending &&
            still &&
            isContextBreakdownUnsupported(_breakdownScope(owner));
        final finallyPlan = _cvCode(
          () => rust_cv.cvBreakdownFinallyPlan(
            requestActive: requestActive,
            refreshPending: refreshPending,
            stillCurrent: still,
            unsupportedGuarded: unsupportedGuarded,
          ),
          3,
        );
        if (finallyPlan != 0) {
          _breakdownInFlight = false;
          if (finallyPlan == 1) {
            _breakdownRefreshPending = false;
            unawaited(_loadBreakdown());
          } else if (finallyPlan == 2) {
            _breakdownRefreshPending = false;
          }
        }
      } on _CvPlanError {
        // Fence: a plan throw must not skip clearing the in-flight
        // flags for the active request (plan 0 = not the active
        // request: leave another request's flags untouched), then
        // fail loud.
        if (requestActive) {
          _breakdownInFlight = false;
          _breakdownRefreshPending = false;
        }
        rethrow;
      }
    }
  }

  Future<void> _acceptDrop(ComposerDrag drag) async {
    final owner = chat;
    final plan = classifyDrag(drag);
    final path = plan.path ?? '';
    if (plan.kind == LocalIntake.reference) {
      appendWorkspaceReference(
        _input,
        gatewayContextReference(folder: plan.directory, path: path),
      );
      return;
    }
    if (!File(path).existsSync()) {
      ngToast(context, context.sharedL10n.composer_file_missing);
      return;
    }
    await _stageLocal(plan.kind, path, owner: owner);
  }

  /// The paste the editor's formatter saw, handled once the text is in the
  /// controller (see [_onDraftEdit]): a formatter must not edit the field.
  PastedChunk? _pendingPaste;

  Future<void> _consumePaste(PastedChunk chunk) async {
    final owner = chat;
    final path = clipboardPath(chunk.text);
    var exists = false;
    var directory = false;
    if (path != null) {
      final type = FileSystemEntity.typeSync(path);
      exists = type != FileSystemEntityType.notFound;
      directory = type == FileSystemEntityType.directory;
    }
    final plan = classifyPaste(
      chunk.text,
      pathExists: exists,
      directory: directory,
    );
    // A folder on this device is not a folder on the gateway: the pasted
    // path stays text rather than becoming a gateway @folder: reference.
    if (plan.kind == LocalIntake.leaveText ||
        plan.kind == LocalIntake.reference) {
      return;
    }
    if (plan.kind == LocalIntake.pastedText) {
      final error = await _queueDraft(
        owner: owner,
        () => owner.attachmentService.preparePastedText(
          text: chunk.text,
          existingDrafts: List.of(_drafts),
        ),
        onStaged: () => _removePasted(chunk),
      );
      if (error != null && mounted) ngToast(context, error);
      return;
    }
    final staged = plan.path;
    if (staged == null) return;
    // The path leaves the text only once its draft is staged: a refused
    // file (no slot, too large, unreadable) keeps what was pasted.
    await _stageLocal(
      plan.kind,
      staged,
      owner: owner,
      onStaged: () => _removePasted(chunk),
    );
  }

  /// Takes the paste out where it was pasted (its caret), never an earlier
  /// copy of the same text; edits since the paste stay.
  void _removePasted(PastedChunk chunk) {
    final next = chunk.removeFrom(_input.text);
    if (next != null) _input.value = next;
  }

  /// Stages one local file as an attachment draft: never sent until the
  /// person sends, within the draft count and size limits the Attach button
  /// uses. [onStaged] runs in the frame the draft appears.
  Future<bool> _stageLocal(
    LocalIntake kind,
    String path, {
    required NgChatController owner,
    VoidCallback? onStaged,
  }) async {
    final name = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).last;
    final error = await _queueDraft(
      owner: owner,
      () => kind == LocalIntake.imageFile
          ? owner.attachmentService.prepareImage(
              sourcePath: path,
              displayName: name,
              existingDrafts: List.of(_drafts),
              mode: AttachmentDraftMode.remoteGateway,
              maxTotalBytes: maxNextGenAttachmentDraftBytes,
            )
          : owner.attachmentService.prepareGenericFile(
              sourcePath: path,
              displayName: name,
              mediaType:
                  attachmentMimeType(
                    name.contains('.')
                        ? name.split('.').last.toLowerCase()
                        : '',
                  ) ??
                  'application/octet-stream',
              existingDrafts: List.of(_drafts),
              maxFileBytes: maxNextGenAttachmentBytes,
              maxTotalBytes: maxNextGenAttachmentDraftBytes,
            ),
      onStaged: onStaged,
      unreadable: ngL.ng_couldn_t_read(path),
    );
    if (error == null) return true;
    if (mounted) ngToast(context, error);
    return false;
  }

  /// This composer's intake, one draft at a time (see
  /// [ComposerIntakeQueue]): drops, pastes, keyboard images, the Attach
  /// picker and files-panel drags all stage through it.
  final _intake = ComposerIntakeQueue();

  /// Prepares one draft in the intake queue: the free-slot check and the
  /// prepare see every draft staged before this one, so overlapping intake
  /// never passes [maxRemoteAttachmentDrafts] together. Returns null once
  /// the draft is staged ([onStaged] runs in the same frame), else why not.
  ///
  /// [owner] is the chat the intake started in. If this composer belongs to
  /// another chat by the time the job runs or its prepare finishes (a host
  /// that swaps the chat without remounting the view), the draft is dropped,
  /// never staged in the other chat.
  Future<String?> _queueDraft(
    Future<AttachmentDraft> Function() prepare, {
    required NgChatController owner,
    VoidCallback? onStaged,
    String? unreadable,
  }) => _intake.run(() async {
    if (_cv2Plan(
          () => rust_cv.cv2QueueDraftOwnerSilent(
            mounted: mounted,
            ownerSame: identical(owner, chat),
          ),
          1,
        ) ==
        1) {
      return '';
    }
    if (_slotsLeft <= 0) {
      return ngL.ng_you_can_attach_up_to_files(maxRemoteAttachmentDrafts);
    }
    final AttachmentDraft draft;
    try {
      draft = await prepare();
    } on AndroidSharePlanError {
      rethrow;
    } on AttachmentDraftServicePlanError {
      rethrow;
    } on AttachmentDraftException catch (error) {
      return error.message;
    } catch (error) {
      return unreadable ?? ngL.ng_couldn_t_prepare_that_file(error);
    }
    final int preparePlan;
    try {
      preparePlan = _cv2Plan(
        () => rust_cv.cv2QueueDraftPrepareDrop(
          mounted: mounted,
          ownerSame: identical(owner, chat),
          slotsLeft: _slotsLeft,
        ),
        1,
      );
    } catch (_) {
      // Fence: the prepared draft is neither staged nor leaked when the
      // plan throws; remove it first, then rethrow.
      await owner.attachmentService.removeAll([draft]);
      rethrow;
    }
    if (preparePlan == 1) {
      await owner.attachmentService.removeAll([draft]);
      return mounted && identical(owner, chat)
          ? ngL.ng_you_can_attach_up_to_files(maxRemoteAttachmentDrafts)
          : '';
    }
    setState(() => _drafts.add(draft));
    onStaged?.call();
    return null;
  });

  /// Files dropped from the OS: each file becomes a draft; a folder cannot.
  Future<void> _acceptOsFiles(
    List<OsIntakeFile> files, {
    NgChatController? owner,
  }) async {
    final intakeOwner = owner ?? chat;
    for (final file in files) {
      if (!mounted || !identical(intakeOwner, chat)) return;
      if (file.directory) {
        ngToast(context, context.sharedL10n.composer_drop_folder_unsupported);
        continue;
      }
      final kind = looksLikeImagePath(file.path)
          ? LocalIntake.imageFile
          : LocalIntake.genericFile;
      final staged = await withDroppedFileAccess(
        file,
        () => _stageLocal(kind, file.path, owner: intakeOwner),
      );
      if (_cv2Plan(
            () => rust_cv.cv2DropStagedSlots(
              staged: staged,
              slotsLeft: _slotsLeft,
            ),
            1,
          ) ==
          1) {
        return;
      }
    }
  }

  /// Cmd/Ctrl+V with files or an image on the clipboard.
  Future<void> _acceptClipboard(ClipboardAttachment found) async {
    final owner = chat;
    final image = found.image;
    if (image != null) {
      await _acceptImageBytes(image, 'image/png', owner: owner);
      return;
    }
    await _acceptOsFiles(await osIntakeFilesFor(found.files), owner: owner);
  }

  /// A pasted or keyboard-inserted image.
  Future<void> _acceptImageBytes(
    Uint8List bytes,
    String mimeType, {
    NgChatController? owner,
  }) async {
    final intakeOwner = owner ?? chat;
    final String path;
    try {
      path = await stageComposerImageBytes(bytes, mimeType: mimeType);
    } catch (_) {
      if (mounted) {
        ngToast(
          context,
          ngL.ng_couldn_t_prepare_that_file(ngL.ng_release_chat_image),
        );
      }
      return;
    }
    try {
      if (mounted) {
        await _stageLocal(LocalIntake.imageFile, path, owner: intakeOwner);
      }
    } finally {
      // The draft holds its own sanitised copy (or there is no draft).
      await discardStagedComposerImage(path);
    }
  }

  /// Runs a typed `/command`, the way Kyllene does: NextGen's own `/new`,
  /// `/reset`, `/stop` and bare `/model` here, anything the gateway would
  /// run there (see [NgSlashCatalog.runsOnGateway]). Returns false when
  /// [text] is ordinary text to send as a prompt.
  Future<bool> _runCommand(NgSlashLine command, String text) async {
    if (await _runDedicated(command, text)) return true;
    if (!mounted || _input.text.trim() != text) return true;
    switch (command.name) {
      case 'new' || 'reset':
        if (widget.onNewChat == null) {
          ngToast(context, ngL.ng_release_chat_start_new_main_screen);
          return true;
        }
        _input.clear();
        widget.onNewChat!();
        return true;
      case 'stop':
        _input.clear();
        if (chat.running) {
          await chat.stop();
        } else {
          ngToast(context, ngL.ng_slash_command_nothing_running);
        }
        return true;
      case 'model' when command.arg.isEmpty:
        _input.clear();
        await showNgModelSheet(context, chat);
        return true;
      case 'kanban' when command.arg.isEmpty:
        _input.clear();
        final gateway = chat.gateway;
        final conn = gateway.connection;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => KanbanBoardScreen(
              owner: gateway.workspace,
              route: gateway.workspace.route(),
              connection: conn,
            ),
          ),
        );
        return true;
      case 'catalog' when command.arg.isEmpty:
        _input.clear();
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/discover'),
            builder: (_) => const NgDiscoverPage(),
          ),
        );
        return true;
      case 'bots' when command.arg.isEmpty:
        _input.clear();
        final gateway = chat.gateway;
        final conn = gateway.connection;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BotsScreen(
              owner: gateway.workspace,
              route: gateway.workspace.route(),
              connection: conn,
              events: gateway.events,
              reconnected: gateway.reconnected,
            ),
          ),
        );
        return true;
      case 'wake':
        final arg = command.arg.trim().toLowerCase();
        _input.clear();
        final sid = chat.storedId ?? chat.runtimeId;
        switch (arg) {
          case '' || 'toggle':
            final ok = await _wake.toggle(sessionId: sid);
            if (!ok && mounted && _wake.state.notice.isNotEmpty) {
              ngToast(context, _wake.state.notice);
            }
          case 'on' || 'start':
            final ok = await _wake.startExplicit(sessionId: sid);
            if (!ok && mounted && _wake.state.notice.isNotEmpty) {
              ngToast(context, _wake.state.notice);
            }
          case 'off' || 'stop':
            await _wake.stopExplicit();
          case 'status':
            final st = await _wake.refreshStatus();
            if (mounted) {
              final status = st.listening
                  ? ngL.ng_wake_status_listening(st.phrase)
                  : ngL.ng_wake_status_off(st.phrase);
              ngToast(
                context,
                st.notice.isNotEmpty
                    ? ngL.ng_rel_chat_wake_status_notice(status, st.notice)
                    : status,
              );
            }
          default:
            await showGatewayWakeSheet(
              context,
              controller: _wake,
              sessionId: sid,
            );
        }
        return true;
    }
    final owner = chat;
    _decidingCommand = true;
    final bool runs;
    try {
      _slashCatalog.scopeTo(owner.gateway, sessionId: owner.runtimeId);
      runs = await _slashCatalog.runsOnGateway(command.name);
    } on SlashCatalogPlanError catch (e, st) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'slash'),
      );
      return true;
    } finally {
      _decidingCommand = false;
    }
    if (!runs) return false;
    // Edited or switched while deciding: run nothing; the new draft stays.
    if (!mounted ||
        !identical(owner, widget.chat) ||
        _input.text.trim() != text) {
      return true;
    }
    _input.clear();
    final NgCommandOutcome outcome;
    try {
      outcome = await owner.runCommand(command);
    } on SlashCatalogPlanError {
      if (mounted && identical(owner, widget.chat) && _input.text.isEmpty) {
        _setComposer(text);
      }
      rethrow;
    } on SlashErrorPlanError {
      if (mounted && identical(owner, widget.chat) && _input.text.isEmpty) {
        _setComposer(text);
      }
      rethrow;
    } on NgSlashExecPlanError {
      if (mounted && identical(owner, widget.chat) && _input.text.isEmpty) {
        _setComposer(text);
      }
      rethrow;
    }
    if (!mounted || !identical(owner, widget.chat)) return true;
    final composerFree = _input.text.trim().isEmpty;
    final card = outcome.item;
    final resultCode = switch (outcome.result) {
      NgCommandResult.unsupported => 0,
      NgCommandResult.prefill => 1,
      _ when outcome.keepsDraft => 2,
      _ => 3,
    };
    final outcomePlan = _cvCode(
      () => rust_cv.cvCommandOutcomePlan(
        resultCode: resultCode,
        composerFree: composerFree,
        running: owner.running,
        cardPresent: card != null,
      ),
      6,
    );
    switch (outcomePlan) {
      case 0:
        // An older gateway without `slash.exec`: nothing ran, so the line is
        // sent as the prompt it always was.
        _setComposer(text);
        return false;
      case 1:
        owner.enqueue(text);
      case 2:
        await owner.send(text);
      case 3:
        _setComposer(outcome.text);
        if (card != null) owner.settleCommand(card);
      case 4:
        // Never write over newer typing: the text stays on the card.
        owner.settleCommand(card!, text: outcome.text);
      case 5:
        // Nothing ran, or it may not have: never resend, keep the line.
        _setComposer(text);
      case _:
        break;
    }
    return true;
  }

  void _setComposer(String text) {
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _openGatewayQueue(NgChatController source, String stored) {
    final writer = _draftWriter, revision = writer.revision;
    final text = _drafts.isEmpty ? _input.text : '';
    final owner = source.gateway.workspace;
    GatewayQueueScreen.open(
      context,
      owner,
      owner.route(storedSessionId: stored),
      draft: text,
      onAdmitted: (sent) {
        if (mounted &&
            chat == source &&
            writer == _draftWriter &&
            source.draftOwnerCurrent &&
            source.storedId == stored &&
            writer.revision == revision &&
            sent == text &&
            text.isNotEmpty &&
            _drafts.isEmpty) {
          _input.clear();
        }
      },
    );
  }

  Future<String?> _busyChoice() {
    final c = NgColors.of(context);
    return showNgSheet<String>(
      context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                ngL.ng_hermes_is_still_working,
                style: NgType.title.copyWith(color: c.text),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.alt_route),
              title: Text(ngL.ng_steer),
              subtitle: Text(ngL.ng_adds_this_to_the_running_turn),
              onTap: () => Navigator.pop(context, 'steer'),
            ),
            ListTile(
              leading: const Icon(Icons.queue),
              title: Text(ngL.ng_queue),
              subtitle: Text(ngL.ng_sends_it_when_the_turn_finishes),
              onTap: () => Navigator.pop(context, 'queue'),
            ),
            ListTile(
              leading: Icon(Icons.stop_circle_outlined, color: c.danger),
              title: Text(ngL.ng_stop_and_send),
              subtitle: Text(ngL.ng_stops_the_turn_then_sends_this),
              onTap: () => Navigator.pop(context, 'stop'),
            ),
          ],
        ),
      ),
    );
  }

  void _onVoiceComposerChanged() {
    if (!mounted) return;
    final listening = _voiceComposer.listening;
    final status = _voiceComposer.status;
    if (_wasDictating &&
        !listening &&
        !_voiceComposer.paused &&
        status != null &&
        status != 'Dictation ready to edit') {
      ngToast(context, ngL.ng_dictation_stopped(status));
    }
    _wasDictating = listening;
    _syncWakeVoicePause();
    setState(() {});
  }

  void _cancelDictation() {
    _dictationIntent++;
    if (!_voiceComposerBound) return;
    if (_voiceComposer.listening || _voiceComposer.starting) {
      unawaited(_voiceComposer.cancel());
    } else if (_voiceComposer.paused) {
      _voiceComposer.clearPaused();
    }
  }

  Future<void> _toggleDictation() async {
    if (isParkedAutomotive) return;
    if (_voiceComposer.listening) {
      await _voiceComposer.stop();
      return;
    }
    await _startDictation();
  }

  Future<void> _startDictation() async {
    if (_cvBool(
      () => rust_cv.cvStartDictationBlocked(
        parkedAutomotive: isParkedAutomotive,
        startingDictation: _startingDictation,
        listening: _voiceComposer.listening,
        starting: _voiceComposer.starting,
        releasing: _voiceComposer.releasing,
        liveActive: _liveEngine?.active == true,
      ),
    )) {
      return;
    }
    final intent = ++_dictationIntent;
    final owner = chat;
    setState(() => _startingDictation = true);
    _syncWakeVoicePause();
    try {
      await _wake.pauseForVoice();
      final prefs = await SharedPreferences.getInstance();
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      final backgrounded =
          lifecycle == AppLifecycleState.paused ||
          lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.detached;
      if (!mounted ||
          intent != _dictationIntent ||
          !identical(owner, chat) ||
          ModalRoute.isCurrentOf(context) == false ||
          backgrounded) {
        return;
      }
      final started = await _voiceComposer.start(
        localeId: sttLocaleIdFromPreferences(prefs),
      );
      if (!started && mounted && intent == _dictationIntent) {
        final status = _voiceComposer.status;
        ngToast(
          context,
          status == null || status == 'Speech recognition is unavailable'
              ? ngL.ng_speech_recognition_isn_t_available
              : ngL.ng_dictation_stopped(status),
        );
      }
    } finally {
      if (mounted) setState(() => _startingDictation = false);
      _syncWakeVoicePause();
    }
  }

  String _subtitle(NgConnectionState state) {
    if (!state.isConnected) return state.label;
    if (chat.running) {
      final started = chat.turnStartedAt;
      final secs = started == null
          ? 0
          : DateTime.now().difference(started).inSeconds;
      final step = chat.status?.trim();
      return [
        ngL.ng_working,
        if (step != null && step.isNotEmpty) step,
        if (secs > 0) ngL.ng_release_elapsed_seconds(secs),
      ].join(' · ');
    }
    return chat.model ?? ngL.ng_ready;
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final gateway = NgScope.of(context).gateway;
    // Render state (embed consent, revisions, video memory) is scoped per
    // connection and chat; presence reports only this chat's own socket.
    return NgGenerationSpeedBoundary(
      chat: chat,
      child: RenderScope(
        connection: renderConnectionKey(chat.gateway.connection),
        chat: chat.storedId ?? 'draft:${identityHashCode(chat)}',
        child: ChatPresence(
          target: () {
            final socket = chat.gateway.socket;
            final runtime = chat.runtimeId;
            return socket != null &&
                    runtime != null &&
                    chat.gateway.storedIdFor(runtime) == chat.storedId
                ? (socket, runtime)
                : null;
          },
          // As the controller names it for the completion cue.
          cueKey: () {
            final id = chat.storedId ?? chat.runtimeId;
            return id == null ? null : '${chat.gateway.connection.id}|$id';
          },
          // A wide chat opens the Kanban board beside itself (the dock's rows).
          child: KanbanPaneHost(child: _buildScoped(c, gateway)),
        ),
      ),
    );
  }

  Widget _buildScoped(NgColors c, NextGenGateway gateway) {
    return _preview.layout(
      chat: _buildChat(c, gateway),
      storedId: chat.storedId,
      service: chat.attachmentService,
      existing: _drafts,
      update: setState,
      commit: (text, crops) {
        if (_preparing || chat.running) {
          throw AttachmentDraftException(
            context.sharedL10n.release_chat_wait_for_composer,
          );
        }
        // A drop or paste may have staged drafts while the crops prepared.
        chat.attachmentService.validateRemoteDrafts(
          [..._drafts, ...crops],
          maxFileBytes: maxNextGenAttachmentBytes,
          maxTotalBytes: maxNextGenAttachmentDraftBytes,
        );
        setState(() {
          _drafts.addAll(crops);
          appendPreviewText(_input, text);
        });
      },
    );
  }

  Widget _buildChat(NgColors c, NextGenGateway gateway) {
    final view = ListenableBuilder(
      // The radio switching on or off adds or drops its narrow-pane entry.
      listenable: Listenable.merge([
        gateway,
        presentationToolsListenable(context),
      ]),
      builder: (context, _) {
        final state = gateway.state;
        final fileChat = chat;
        final fileId = chat.storedId;
        final fileOwner = identical(fileChat.gateway, gateway)
            ? gateway.workspace
            : null;
        final parentId = chat.storedId;
        final workers = parentId == null || chat.runtimeId == null
            ? null
            : WorkspaceWorkersScreen.capture(
                chat.gateway.workspace,
                chat.gateway.connection.label,
                storedSessionId: parentId,
              );
        final showQueue = workers != null && gateway.sessionAuthority;
        // Measure the pane, not the window: phones and narrow parallel panes
        // get one tools menu so the app bar never overflows.
        return LayoutBuilder(
          builder: (context, box) {
            final compactTools = box.maxWidth < 480;
            final radio = compactTools ? compactRadioTool(context) : null;
            return Scaffold(
              backgroundColor: c.background,
              appBar: AppBar(
                backgroundColor: c.background,
                surfaceTintColor: Colors.transparent,
                automaticallyImplyLeading: false,
                leading: widget.onClose != null
                    ? CloseButton(onPressed: widget.onClose)
                    : widget.onOpenSidebar == null
                    ? null
                    : ListenableBuilder(
                        listenable: widget.sessions == null
                            ? const _NoListenable()
                            : Listenable.merge([widget.sessions, gateway]),
                        builder: (context, _) {
                          final unread = widget.sessions?.unreadCount ?? 0;
                          final dot = switch (widget.sessions?.topAttention) {
                            NgChatAttention.waiting => c.warning,
                            NgChatAttention.finished => c.success,
                            _ => c.accent,
                          };
                          return IconButton(
                            key: const ValueKey('ng-sidebar-button'),
                            tooltip: unread > 0
                                ? ngL.ng_chats_unread(unread)
                                : ngL.ng_chats,
                            icon: Badge(
                              isLabelVisible: unread > 0,
                              smallSize: 8,
                              backgroundColor: dot,
                              child: const Icon(Icons.view_sidebar_outlined),
                            ),
                            onPressed: widget.onOpenSidebar,
                          );
                        },
                      ),
                titleSpacing: 0,
                // Title + connection subtitle as one named node
                // (WCAG 1.3.1/4.1.2): a button with a rename hint
                // when rename is possible, a plain header for a
                // new chat. The subtitle words carry the
                // connection state, not its colour alone (1.4.1).
                title: Semantics(
                  container: true,
                  header: true,
                  button: !chat.isNew,
                  label:
                      '${chat.title.isEmpty ? ngL.ng_new_chat : chat.title}'
                      ' · ${_subtitle(state)}',
                  hint: chat.isNew ? null : ngL.ng_rename_chat,
                  onTap: chat.isNew ? null : _rename,
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      onTap: chat.isNew ? null : _rename,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            chat.title.isEmpty ? ngL.ng_new_chat : chat.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.heading.copyWith(color: c.text),
                          ),
                          Text(
                            _subtitle(state),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.caption.copyWith(
                              color: state.isConnected ? c.text3 : c.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  PresentationChrome(
                    compact: compactTools,
                    activity: chat.running
                        ? PetActivity.working
                        : _companionUnread
                        ? PetActivity.completed
                        : PetActivity.idle,
                    unread: _companionUnread,
                    onCompose: () {
                      setState(() => _companionUnread = false);
                      _focus.requestFocus();
                    },
                  ),
                  if (chat.items.isNotEmpty)
                    IconButton(
                      tooltip:
                          context.sharedL10n.release_chat_find_in_transcript,
                      icon: const Icon(Icons.find_in_page_outlined),
                      onPressed: () => _reader.currentState?.open(),
                    ),
                  if (fileId != null && fileOwner != null && !_showSessionFiles)
                    IconButton(
                      tooltip: context
                          .sharedL10n
                          .release_core_session_files_view_session_files,
                      icon: const Icon(Icons.account_tree_outlined),
                      onPressed: () => setState(() => _showSessionFiles = true),
                    ),
                  if (!compactTools) ...[
                    GatewayWakeToolbarButton(
                      controller: _wake,
                      sessionId: chat.storedId ?? chat.runtimeId,
                      onNotice: (msg) => ngToast(context, msg),
                    ),
                    if (_voiceMode.hasStatus)
                      IconButton(
                        key: const ValueKey('voice-engine-toolbar'),
                        tooltip: ngL.voice_engine_title,
                        icon: const Icon(Icons.graphic_eq),
                        onPressed: () => unawaited(
                          showVoiceEngineSheet(
                            context,
                            controller: _voiceMode,
                            disabled: _liveEngine?.active == true,
                          ),
                        ),
                      ),
                    if (widget.onOpenCommandPalette != null)
                      IconButton(
                        key: const ValueKey('app-command-palette-button'),
                        tooltip: ngL.palette_open,
                        icon: const Icon(Icons.keyboard_command_key),
                        onPressed: widget.onOpenCommandPalette,
                      ),
                    if (chat.storedId case final id?)
                      IconButton(
                        tooltip: context
                            .sharedL10n
                            .release_chat_open_browser_preview,
                        icon: const Icon(Icons.web_asset),
                        onPressed: () => setState(
                          () => _preview.open(chat.gateway.workspace, id),
                        ),
                      ),
                    if (showQueue)
                      IconButton(
                        tooltip: context
                            .sharedL10n
                            .release_core_gateway_queue_screen_gateway_queue,
                        icon: const Icon(Icons.queue),
                        onPressed: () => _openGatewayQueue(chat, parentId!),
                      ),
                    if (workers != null)
                      IconButton(
                        tooltip: ngL.workspace_workers,
                        icon: const Icon(Icons.hub_outlined),
                        onPressed: () => workers.open(context),
                      ),
                    IconButton(
                      key: const ValueKey('session-history'),
                      tooltip: chat.storedId == null
                          ? ngL.ng_import_claude_or_codex
                          : ngL.ng_session_history,
                      // Its own icon: Session files next to it is the tree.
                      icon: const Icon(Icons.manage_history),
                      onPressed: () => _openHistory(chat.storedId),
                    ),
                  ] else
                    // Narrow panes (< 480 px) fold chat tools into one menu.
                    ListenableBuilder(
                      listenable: Listenable.merge([_wake, _voiceMode]),
                      builder: (context, _) => PopupMenuButton<String>(
                        key: const ValueKey('chat-tools-menu'),
                        tooltip: context.sharedL10n.release_chat_more_tools,
                        icon: const Icon(Icons.widgets_outlined),
                        onSelected: (tool) async {
                          if (tool == 'app-command-palette') {
                            widget.onOpenCommandPalette?.call();
                            return;
                          }
                          if (tool == voiceEngineToolValue) {
                            await showVoiceEngineSheet(
                              context,
                              controller: _voiceMode,
                              disabled: _liveEngine?.active == true,
                            );
                            return;
                          }
                          if (tool == wakeWordToolValue) {
                            final sid = chat.storedId ?? chat.runtimeId;
                            final wasOn =
                                _wake.state.listening ||
                                (_wake.state.enabled && _wake.state.paused);
                            final ok = await _wake.toggle(sessionId: sid);
                            if (!ok &&
                                !wasOn &&
                                context.mounted &&
                                _wake.state.notice.isNotEmpty) {
                              ngToast(context, _wake.state.notice);
                            }
                            return;
                          }
                          if (tool == radioToolValue) {
                            final current = compactRadioTool(context);
                            if (current != null) {
                              unawaited(showAresRadioSheet(context, current));
                            }
                            return;
                          }
                          final id = chat.storedId;
                          if (tool == 'browser' && id != null) {
                            setState(
                              () => _preview.open(chat.gateway.workspace, id),
                            );
                          }
                          if (tool == 'queue' && showQueue) {
                            _openGatewayQueue(chat, parentId!);
                          }
                          if (tool == 'workers') workers?.open(context);
                          if (tool == 'history') _openHistory(id);
                        },
                        itemBuilder: (_) => [
                          if (widget.onOpenCommandPalette != null)
                            PopupMenuItem(
                              value: 'app-command-palette',
                              child: ListTile(
                                leading: const Icon(Icons.keyboard_command_key),
                                title: Text(ngL.palette_open),
                              ),
                            ),
                          if (_wake.state.offered)
                            wakeWordToolItem(context, _wake.state),
                          if (_voiceMode.hasStatus)
                            voiceEngineToolItem(context, _voiceMode),
                          if (chat.storedId != null)
                            PopupMenuItem(
                              value: 'browser',
                              child: ListTile(
                                leading: const Icon(Icons.web_asset),
                                title: Text(
                                  context
                                      .sharedL10n
                                      .release_chat_open_browser_preview,
                                ),
                              ),
                            ),
                          if (showQueue)
                            PopupMenuItem(
                              value: 'queue',
                              child: ListTile(
                                leading: const Icon(Icons.queue),
                                title: Text(
                                  context
                                      .sharedL10n
                                      .release_core_gateway_queue_screen_gateway_queue,
                                ),
                              ),
                            ),
                          if (workers != null)
                            PopupMenuItem(
                              value: 'workers',
                              child: ListTile(
                                leading: const Icon(Icons.hub_outlined),
                                title: Text(ngL.workspace_workers),
                              ),
                            ),
                          PopupMenuItem(
                            value: 'history',
                            child: ListTile(
                              leading: const Icon(Icons.manage_history),
                              title: Text(
                                chat.storedId == null
                                    ? ngL.ng_import_claude_or_codex
                                    : ngL.ng_session_history,
                              ),
                            ),
                          ),
                          if (radio != null) radioToolItem(context),
                        ],
                      ),
                    ),
                  if (chat.usage != null)
                    IconButton(
                      tooltip: ngL.ng_usage,
                      icon: const Icon(Icons.data_usage),
                      onPressed: _showUsage,
                    ),
                  if (widget.onNewChat != null)
                    IconButton(
                      tooltip: ngL.ng_new_chat,
                      icon: const Icon(Icons.edit_square),
                      onPressed: widget.onNewChat,
                    ),
                ],
              ),
              body: SessionFilesLayout(
                files: !_showSessionFiles || fileId == null || fileOwner == null
                    ? null
                    : SessionFilesView(
                        owner: fileOwner,
                        route: fileOwner.route(storedSessionId: fileId),
                        audioFilesClient: _filesClient,
                        startOnGit: _openGit,
                        focusGitFile: _gitFocus,
                        onGitClosed: () => setState(() => _openGit = false),
                        onHandOff: (text) {
                          final current = _input.text.trim();
                          _input.text = current.isEmpty
                              ? text
                              : '$current\n$text';
                          setState(() {
                            _openGit = false;
                            _showSessionFiles = false;
                          });
                        },
                        onClose: () =>
                            setState(() => _showSessionFiles = false),
                        onReference: (ref) {
                          if (chat != fileChat ||
                              chat.storedId != fileId ||
                              !identical(
                                NgScope.of(context).gateway,
                                gateway,
                              )) {
                            return;
                          }
                          appendWorkspaceReference(_input, ref);
                          setState(() => _showSessionFiles = false);
                        },
                      ),
                child: Column(
                  children: [
                    if (!state.isConnected) _connectionBanner(c, gateway),
                    // The body's real height under the connection banner:
                    // Scaffold has already taken the keyboard off it, so
                    // cards above the composer size from it.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, body) => Column(
                          children: [
                            Expanded(child: _transcript(c)),
                            // Everything under the transcript shares one
                            // strip bounded by the body (which the keyboard
                            // has already shrunk): the cards keep their own
                            // caps and the composer takes what is left, so
                            // it is never pushed under the keyboard.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: ngComposerStripMaxHeight(
                                  body.maxHeight,
                                ),
                              ),
                              child: _bottomStrip(
                                c,
                                state,
                                gateway,
                                body.maxHeight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    // Item keys restart in every chat controller, so reactions live with
    // this chat's controller and never in a map shared by all chats.
    return ReactionScope(chat: chat, child: transcriptShortcuts(_reader, view));
  }

  /// The dock, the cards and the composer below the transcript. The
  /// composer is flexible within the strip when the strip is bounded.
  Widget _bottomStrip(
    NgColors c,
    NgConnectionState state,
    NextGenGateway gateway,
    double available,
  ) {
    final bounded = available.isFinite;
    final composer = NgSlashCommandInfo(
      chat: chat,
      controller: _input,
      focusNode: _focus,
      catalog: _slashCatalog,
      // Commands run here now, so the card no longer says they are sent as
      // a message.
      showsSentAsMessageNote: false,
      suppressed: _suggestionsOpen,
      child: NgSlashSuggestions(
        // Keep 5.0 argument insertion semantics, with one completion owner.
        appendArgumentSpace: false,
        argumentDebounce: const Duration(milliseconds: 60),
        chat: chat,
        controller: _input,
        focusNode: _focus,
        catalog: _slashCatalog,
        onOpenChanged: (open) {
          if (mounted) setState(() => _suggestionsOpen = open);
        },
        child: _composer(c, state),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgSessionDock(chat: chat, available: available),
        if (chat.canPickProject && _drafts.isEmpty && !_preparing)
          OrphanDraftRecovery(
            key: ObjectKey(_draftWriter),
            writer: _draftWriter,
            editor: _input,
            lookup: chat.gateway.api.getSession,
            isCurrent: () =>
                chat.draftOwnerCurrent &&
                identical(chat.gateway, gateway) &&
                chat.canPickProject &&
                _drafts.isEmpty &&
                !_preparing &&
                !_listening,
          ),
        if (chat.error != null) _errorBar(c),
        if (chat.queued.isNotEmpty) _queue(c),
        GatewayWakeListeningBanner(
          controller: _wake,
          available: available,
          sessionId: chat.storedId ?? chat.runtimeId,
        ),
        // Barge-in keeps the microphone on while a reply is read: say so.
        if (_readAloud.bargeInListening)
          BargeInMicLiveIndicator(
            label: ngL.ng_barge_in_mic_live,
            maxHeight: ngAboveComposerMaxHeight(
              context,
              available: available,
              fraction: 0.15,
              withKeyboard: 0.1,
            ),
          ),
        if (chat.catalog case final operation?)
          CatalogInstallCard(
            key: ValueKey(operation.opId),
            operation: operation,
            respond: (answer) => chat.respondCatalog(operation, answer),
            retry: _retryCatalogRow,
            onDismiss: () => chat.dismissCatalog(operation.opId),
          ),
        // The composer stays below a setup card: a message
        // sent instead of an answer closes the card.
        if (chat.request?.setupBeat case final card?)
          SetupBeatCard(
            key: ValueKey(card.requestId),
            request: card,
            onAnswer: (result) async =>
                chat.sendSetupBeat(card.requestId, result),
          ),
        if (chat.request != null &&
            chat.request!.kind != NgRequestKind.setupBeat)
          _InputPanel(chat: chat, request: chat.request!, available: available)
        else if (bounded)
          Flexible(child: composer)
        else
          composer,
      ],
    );
  }

  Future<void> _rename() async {
    final title = await ngPromptText(
      context,
      title: ngL.ng_rename_chat,
      initial: chat.title,
    );
    if (!mounted || title == null || title.trim().isEmpty) return;
    try {
      await chat.rename(title);
    } catch (e) {
      if (mounted) ngToast(context, ngL.ng_couldn_t_rename(e));
    }
  }

  void _openHistory(String? storedId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SessionHistoryPage(
          owner: chat.gateway.workspace,
          storedSessionId: storedId,
          onRewound: (text) {
            if (!mounted) return;
            chat.resync();
            _input.text = text;
            _input.selection = TextSelection.collapsed(offset: text.length);
          },
          onRestored: () {
            if (mounted) chat.resync();
          },
          onOpenSession: widget.onOpenSessionId == null
              ? null
              : (sessionId, {title}) {
                  unawaited(widget.sessions?.refresh());
                  widget.onOpenSessionId!(sessionId, title: title);
                },
        ),
      ),
    );
  }

  void _showUsage() {
    final u = chat.usage!;
    final c = NgColors.of(context);
    // Label + value read as one node (WCAG 1.3.1).
    Widget row(String k, String v) => Semantics(
      container: true,
      label: '$k · $v',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(k, style: NgType.label.copyWith(color: c.text2)),
              ),
              Text(v, style: NgType.label.copyWith(color: c.text)),
            ],
          ),
        ),
      ),
    );
    showNgSheet<void>(
      context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                label: ngL.ng_this_chat,
                child: ExcludeSemantics(
                  child: Text(
                    ngL.ng_this_chat,
                    style: NgType.title.copyWith(color: c.text),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              row(ngL.ng_input_tokens, ngCompactNumber(u.input)),
              row(ngL.ng_output_tokens, ngCompactNumber(u.output)),
              if (u.reasoning > 0)
                row(ngL.ng_reasoning_tokens, ngCompactNumber(u.reasoning)),
              if (u.cacheRead > 0)
                row(ngL.ng_cache_reads, ngCompactNumber(u.cacheRead)),
              if (u.calls > 0) row(ngL.ng_api_calls, '${u.calls}'),
              if (u.cost != null)
                row(
                  ngL.ng_cost,
                  ngL.ng_rel_chat_cost_amount(u.cost!.toStringAsFixed(4)),
                ),
              if (u.contextUsed != null &&
                  u.contextMax != null &&
                  u.contextMax! > 0) ...[
                row(
                  ngL.ng_context,
                  ngL.ng_rel_chat_context_ratio(
                    ngCompactNumber(u.contextUsed!),
                    ngCompactNumber(u.contextMax!),
                  ),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: (u.contextUsed! / u.contextMax!).clamp(0, 1),
                  borderRadius: BorderRadius.circular(4),
                  // Bar length is not the only signal (WCAG 1.4.1).
                  semanticsLabel: ngL.ng_context,
                  semanticsValue: ngL.ng_rel_chat_context_ratio(
                    ngCompactNumber(u.contextUsed!),
                    ngCompactNumber(u.contextMax!),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _connectionBanner(NgColors c, NextGenGateway gateway) {
    final state = gateway.state;
    final expired = state.phase == NgConnectionPhase.sessionExpired;
    final failed = state.phase == NgConnectionPhase.failed;
    final bannerText = expired
        ? ngL.ng_your_sign_in_expired
        : state.reason == null
        ? state.label
        : ngL.ng_rel_chat_connection_reason(state.label, state.reason!);
    return Container(
      width: double.infinity,
      color: (expired || failed ? c.dangerSoft : c.warningSoft),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            // Connection loss/expiry is a status message
            // (WCAG 4.1.3); the action keeps its own node.
            child: Semantics(
              container: true,
              liveRegion: true,
              label: bannerText,
              child: ExcludeSemantics(
                child: Text(
                  bannerText,
                  style: NgType.bodySmall.copyWith(color: c.text),
                ),
              ),
            ),
          ),
          if (expired)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: NgScope.of(context).signInAgain,
              child: Text(ngL.ng_sign_in_2),
            )
          else
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: gateway.requestRetry,
              child: Text(ngL.ng_retry),
            ),
        ],
      ),
    );
  }

  /// Retry, the way Desktop retries (see [NgChatController.retryLast]).
  /// When an accepted turn has no durable row to replace, nothing is sent:
  /// the prompt comes back to an empty composer so the person can send it
  /// deliberately, and newer typing is never replaced.
  Future<void> _retry() async {
    final owner = chat;
    final last = owner.items
        .whereType<NgUserItem>()
        .where((item) => !item.steered)
        .lastOrNull;
    final result = await owner.retryLast();
    if (!mounted || !identical(owner, widget.chat)) return;
    if (result != NgRetryResult.notFound) return;
    ngToast(context, context.sharedL10n.composer_retry_not_found);
    final text = last?.sentText ?? last?.text;
    if (_cv2Plan(
              () => rust_cv.cv2RetryKeepsTyping(
                textPresent: text != null,
                inputTrimEmpty: _input.text.trim().isEmpty,
                draftCount: _drafts.length,
              ),
              1,
            ) ==
            1 &&
        text != null) {
      _setComposer(text);
    }
  }

  /// The cut an edit or restore of [item] makes, or null (with a notice)
  /// when the saved transcript does not hold the turn yet.
  Future<NgRewindTarget?> _rewindTarget(
    NgChatController owner,
    NgUserItem item,
  ) async {
    final target = await owner.rewindTargetFor(item);
    if (!mounted || !identical(owner, widget.chat)) return null;
    if (target == null) {
      ngToast(context, context.sharedL10n.rewind_target_unsaved);
    }
    return target;
  }

  Future<void> _editTurn(NgUserItem item) async {
    final owner = chat;
    final edited = await showDialog<String>(
      context: context,
      builder: (_) => EditTurnDialog(initialText: item.text),
    );
    if (!mounted || edited == null) return;
    final text = edited.trim();
    if (_cv2Plan(
          () => rust_cv.cv2EditLocalDrop(
            textEmpty: text.isEmpty,
            equalsTrimmed: text == item.text.trim(),
          ),
          1,
        ) ==
        1) {
      return;
    }
    final target = await _rewindTarget(owner, item);
    if (target == null || !mounted) return;
    if (target.laterTurns &&
        !await showRestoreTurnConfirm(
          context,
          body: context.sharedL10n.edit_turn_later_turns_body,
        )) {
      return;
    }
    if (!mounted || !identical(owner, widget.chat)) return;
    await owner.rewindUserTurn(item: item, text: text, target: target);
  }

  Future<void> _restoreTurn(NgUserItem item) async {
    final owner = chat;
    final target = await _rewindTarget(owner, item);
    if (target == null || !mounted) return;
    if (!await showRestoreTurnConfirm(context)) return;
    if (!mounted || !identical(owner, widget.chat)) return;
    await owner.rewindUserTurn(
      item: item,
      text: item.text.trim(),
      target: target,
    );
  }

  Widget _errorBar(NgColors c) {
    final message = chat.error ?? '';
    final surface = chat.turnFailure;
    final aligned =
        surface != null &&
            (surface.message == null || surface.message == message)
        ? surface
        : null;
    final now = DateTime.now().millisecondsSinceEpoch;
    PresentedRecovery recovery;
    try {
      recovery = presentRecovery(aligned, nowMs: now);
    } on FailureRecoveryPlanError {
      // Build fence: plain retry-only card, never crash build.
      recovery = const PresentedRecovery(
        primary: RecoveryAction.retry,
        secondary: null,
        omittedExternal: false,
      );
    }
    return Padding(
      key: ValueKey(c.dangerSoft),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: FailureRecoveryCard(
        message: message,
        recovery: recovery,
        diagnosticsText: formatErrorDiagnostics(
          errorText: message,
          surface: aligned,
          model: chat.model,
          provider: chat.provider,
        ),
        showDiagnostics: showsDiagnostics(aligned),
        resetsAt: aligned?.resetsAt,
        onDismiss: () => setState(() {
          chat.error = null;
          chat.turnFailure = null;
        }),
        onRetry: () {
          setState(() {
            chat.error = null;
            chat.turnFailure = null;
          });
          unawaited(_retry());
        },
        onCompress: _compressChat,
        onChooseModel: () => showNgModelSheet(context, chat),
        onSwitchTo: _switchToSuggested,
        onNewSession: widget.onNewChat,
        onEdit: _editFailedPrompt,
      ),
    );
  }

  Future<void> _editLocal(NgQueued row) async {
    final source = chat;
    source.beginLocalEdit(row);
    var draft = row.text;
    try {
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            context
                .sharedL10n
                .release_core_client_held_queue_bar_edit_unsent_prompt,
          ),
          content: TextFormField(
            initialValue: draft,
            onChanged: (v) => draft = v,
            maxLines: 4,
            // Named field (WCAG 3.3.2/4.1.2), same words as the
            // dialog title.
            decoration: InputDecoration(
              labelText: context
                  .sharedL10n
                  .release_core_client_held_queue_bar_edit_unsent_prompt,
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context),
              child: Text(context.sharedL10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, draft),
              child: Text(context.sharedL10n.save),
            ),
          ],
        ),
      );
      if (mounted && source == chat && result != null) {
        source.editLocalQueue(row, result);
      }
    } finally {
      source.endLocalEdit(row);
    }
  }

  NgQueued? _queuedByKey(String id) {
    for (final row in chat.queued) {
      if (row.key == id) return row;
    }
    return null;
  }

  Widget _queue(NgColors _) => ClientHeldQueueBar(
    count: chat.queued.length,
    parked: chat.localQueuePaused,
    rows: [
      for (final row in chat.queued)
        ClientHeldQueueRow(
          id: row.key,
          text: row.display ?? row.text,
          canEdit: row.display == null,
        ),
    ],
    onResume: () => chat.setLocalQueuePaused(false),
    onSend: (id) {
      final row = _queuedByKey(id);
      if (row != null) unawaited(chat.sendQueuedNow(row));
    },
    onRemove: (id) {
      final row = _queuedByKey(id);
      if (row != null) chat.unqueue(row);
    },
    onEdit: (id) {
      final row = _queuedByKey(id);
      if (row != null) unawaited(_editLocal(row));
    },
  );

  Widget _transcript(NgColors c) {
    if (chat.loadingHistory && chat.items.isEmpty) {
      return Center(
        child: CircularProgressIndicator(semanticsLabel: ngL.loading),
      );
    }
    if (chat.items.isEmpty) {
      final brand = chat.isNew && chat.historyError == null;
      return NgGlow(
        child: LayoutBuilder(
          builder: (context, box) {
            final header = brand
                ? ngNewChatBrand(
                    box.maxHeight,
                    textScale: MediaQuery.textScalerOf(context).scale(1),
                  )
                : null;
            NgEmpty empty(String? body) => NgEmpty(
              header: header,
              icon: Icons.auto_awesome,
              // A history failure is announced (WCAG 4.1.3); the
              // ordinary empty greeting is not live.
              liveRegion: chat.historyError != null,
              title: chat.historyError ?? ngL.ng_what_should_we_work_on,
              titleWidget: chat.canPickProject && chat.historyError == null
                  ? NgProjectGreeting(chat: chat)
                  : null,
              body: body,
            );
            if (chat.historyError != null) return empty(null);
            final scope = NgScope.of(context);
            if (!scope.connection.isLocalDevice) {
              return empty(ngL.ng_ask_hermes_anything_it_can_run);
            }
            // The device account says what the current model can really
            // do, from the server's tool sets and model routes.
            final caps = NgModelCapabilities.of(scope.gateway.dashboard);
            unawaited(caps.load());
            return ListenableBuilder(
              listenable: caps,
              builder: (context, _) =>
                  empty(ngLocalGreeting(caps, chat.provider, chat.model)),
            );
          },
        ),
      );
    }
    final items = chat.items;
    final lastUserIndex = items.lastIndexWhere((i) => i is NgUserItem);
    final lead = chat.running ? 1 : 0;
    final older = chat.hasOlder || chat.loadingOlder ? 1 : 0;
    // Stable keys let rows keep their state (open tool rows, thinking) and
    // their place when a reply grows or an earlier page arrives.
    final indexOf = <Object, int>{
      for (var i = 0; i < items.length; i++)
        ValueKey(items[i].key): items.length - 1 - i + lead,
    };
    if (_cv2Plan(
          () => rust_cv.cv2OlderAutoLoad(
            older: older,
            hasOlder: chat.hasOlder,
            loadingOlder: chat.loadingOlder,
          ),
          1,
        ) ==
        1) {
      // A short first page may not fill the screen to scroll.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeLoadOlder(auto: true);
      });
    }
    final scope = NgScope.of(context);
    return TranscriptReader(
      key: _reader,
      owner: chat,
      scroll: _scroll,
      reverse: true,
      storageKey: chat.storedId == null
          ? null
          : readingPositionKey(
              'nextgen',
              scope.connection.id,
              scope.gateway.profile,
              chat.storedId!,
            ),
      entries: () => [
        for (final (i, item) in items.indexed)
          if (item is NgUserItem ||
              (item is NgAssistantItem && !_ngSilentSpeechSuppressed(item)) ||
              item is NgNoticeItem)
            (
              id: item.key,
              index: items.length - 1 - i + lead,
              text: switch (item) {
                NgUserItem() => item.text,
                NgAssistantItem() => item.text,
                NgNoticeItem() => item.text,
                _ => '',
              },
              prompt: item is NgUserItem,
            ),
      ],
      child: ListView.builder(
        key: const ValueKey('ng-transcript'),
        controller: _scroll,
        reverse: true,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        itemCount: items.length + lead + older,
        findChildIndexCallback: (key) => indexOf[key],
        itemBuilder: (context, index) {
          if (chat.running && index == 0) return _statusLine(c);
          if (older == 1 && index == items.length + lead) {
            return Padding(
              key: const ValueKey('ng-loading-older'),
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  // Busy with a name (WCAG 4.1.3), same pattern as
                  // the Bots/Fleet/Discover loading labels.
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: ngL.loading,
                  ),
                ),
              ),
            );
          }
          final i = items.length - 1 - (index - lead);
          final item = items[i];
          return KeyedSubtree(
            key: ValueKey(item.key),
            child: _row(c, item, i, lastUserIndex),
          );
        },
      ),
    );
  }

  bool _latestAssistant(List<NgItem> items, NgAssistantItem item) {
    final index = items.indexOf(item);
    final lastUser = items.lastIndexWhere((entry) => entry is NgUserItem);
    final hasLaterAssistant =
        index >= 0 &&
        items.skip(index + 1).any((entry) => entry is NgAssistantItem);
    return _cvBool(
      () => rust_cv.cvLatestAssistant(
        index: index,
        lastUserIndex: lastUser,
        hasLaterAssistant: hasLaterAssistant,
      ),
    );
  }

  Widget _row(NgColors c, NgItem item, int i, int lastUserIndex) {
    if (item is NgAssistantItem && _ngSilentRowSuppressed(item)) {
      return const SizedBox.shrink();
    }
    final items = chat.items;
    return switch (item) {
      NgUserItem() => _UserBubble(
        item: item,
        files: _filesClient,
        filesIdentity: (NgScope.of(context).gateway, chat.storedId),
        onRetry: i == lastUserIndex && !chat.running && !item.recoverInComposer
            ? () => unawaited(_retry())
            : null,
        onEdit: !item.pending && item.failure == null
            ? () => unawaited(_editTurn(item))
            : null,
        onRestore: !item.pending && item.failure == null
            ? () => unawaited(_restoreTurn(item))
            : null,
      ),
      NgAssistantItem() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AssistantBlock(
            item: item,
            files: _filesClient,
            filesIdentity: (NgScope.of(context).gateway, chat.storedId),
            last: i == items.length - 1,
            onRetry: i == items.length - 1 && !chat.running
                ? () => unawaited(_retry())
                : null,
            readAloud: _readAloud,
            readHtml: _readWidgetHtml,
            onIntent: _deliverWidgetIntent,
            onOpenSession: widget.onOpenSessionId,
          ),
          if (!item.open &&
              _latestAssistant(items, item) &&
              chat.storedId != null &&
              identical(chat.gateway, NgScope.of(context).gateway))
            TurnChangedFilesCard(
              files: changedFilesFromToolParts([
                for (final tool in item.tools)
                  (
                    name: tool.name,
                    args: tool.input,
                    result: tool.output,
                    failed: tool.failed,
                    running: tool.running,
                  ),
              ]),
              onOpen: (file) => setState(() {
                _showSessionFiles = true;
                _openGit = true;
                _gitFocus = file.path;
              }),
            ),
        ],
      ),
      NgSystemItem() => _SystemCard(item: item),
      NgCommandItem() => _CommandCard(item: item),
      NgNoticeItem() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: transcriptBody(
          // An error notice is announced when it appears (WCAG
          // 4.1.3); red text alone must not carry it (1.4.1).
          // Ordinary notices stay non-live so history does not spam.
          Semantics(
            liveRegion: item.error,
            child: Text(
              item.time == null
                  ? item.text
                  : ngL.ng_rel_chat_notice_time(
                      item.text,
                      ngStamp(context, item.time!),
                    ),
              textAlign: TextAlign.center,
              style: NgType.caption.copyWith(
                color: item.error ? c.danger : c.text3,
              ),
            ),
          ),
        ),
      ),
    };
  }

  Widget _statusLine(NgColors c) {
    final frame = chat.thinkingFrame ?? chat.status;
    final label = frame == null || frame.isEmpty
        ? ngL.ng_working
        : ngL.ng_working_2(frame);
    // One live status node (WCAG 4.1.3): the spinner is decorative
    // next to its own label, so it is excluded instead of becoming
    // a second, unnamed busy node. An unchanged label does not
    // re-announce on the 1s ticker rebuild.
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgType.bodySmall.copyWith(color: c.text3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _composer(NgColors c, NgConnectionState state) {
    final hasText = _input.text.trim().isNotEmpty;
    final canSend =
        !_listening &&
        !_startingDictation &&
        !_voiceComposer.starting &&
        (hasText || (_drafts.isNotEmpty && !chat.running));
    final modelLabel = [
      chat.model == null ? ngL.ng_default_model : _shortModel(chat.model!),
      if (chat.reasoningEffort != null && chat.reasoningEffort!.isNotEmpty)
        ngRouteEffortLabel(chat.reasoningEffort, chat.reasoningEffortWire),
    ].join(' · ');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (chat.running && chat.draftOwnerCurrent) {
            unawaited(chat.stop());
          }
        },
      },
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Container(
            decoration: BoxDecoration(
              color: c.input,
              borderRadius: BorderRadius.circular(NgRadii.xl),
              border: Border.all(color: c.stroke),
            ),
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: LayoutBuilder(
              builder: (context, box) => _composerColumn(
                box.maxHeight,
                extras: [
                  if (_imageRestoreRevision() != null)
                    PreparedImageRecovery(
                      target: chat.imageTarget!,
                      revision: () => _draftWriter.hasConfirmedEmptyDraft
                          ? _imageRestoreRevision()
                          : null,
                      install: (text, drafts) {
                        setState(() => _drafts.addAll(drafts));
                        _setComposer(text);
                      },
                    ),
                  if (_drafts.isNotEmpty || _preparing)
                    SizedBox(
                      height: 48,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                        children: [
                          for (final d in _drafts)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InputChip(
                                avatar: Icon(
                                  d.kind == AttachmentDraftKind.image
                                      ? Icons.image_outlined
                                      : Icons.insert_drive_file_outlined,
                                  size: 16,
                                ),
                                label: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 160,
                                  ),
                                  child: Text(
                                    d.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                deleteButtonTooltipMessage:
                                    '${ngL.ng_remove} · ${d.name}',
                                onDeleted: () => _removeDraft(d),
                              ),
                            ),
                          if (_preparing)
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  semanticsLabel: ngL.loading,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  for (final draft in _drafts)
                    AttachmentDraftAudioPreview(
                      key: ValueKey(('audio', draft.id)),
                      draft: draft,
                      showName: true,
                      owner: chat,
                    ),
                  // Stacked above the editor: bounded by the keyboard-aware
                  // share and scrolling inside, so the editor stays above the
                  // keyboard. Status lives in the composer menu (no extra row
                  // until an item is on); a narrow pane folds the breakdown.
                  LayoutBuilder(
                    builder: (context, box) => ComposerContextStatus(
                      key: ObjectKey(chat),
                      layout: _status,
                      usage: _usageReading,
                      cacheStatus: chat.promptCacheWarmUntil != null
                          ? PromptCacheStatus(
                              until: chat.promptCacheWarmUntil,
                              turnStartedAt:
                                  chat.running &&
                                      !_status.visible('running-timer')
                                  ? chat.turnStartedAt
                                  : null,
                            )
                          : null,
                      breakdown: _breakdown,
                      breakdownLoading: _breakdownLoading,
                      preferUsageContext:
                          _usageContextSeq > _breakdownContextSeq,
                      runningSinceMs: _runningSinceMs,
                      showMenu: false,
                      compact: box.maxWidth < 480,
                      maxHeight: ngAboveComposerMaxHeight(
                        context,
                        fraction: 0.25,
                        withKeyboard: 0.15,
                      ),
                      onLayout: _setStatus,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: ngAboveComposerMaxHeight(
                        context,
                        fraction: 0.35,
                        withKeyboard: 0.2,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: ComposerReferenceAssist(
                        controller: _input,
                        cacheScope: (chat.gateway, chat.storedId),
                        mentionNames: _mentionNames,
                        completePath: (query) async {
                          final owner = chat;
                          final result = await owner.gateway.call(
                            'complete.path',
                            pathCompletionParams(
                              query: query,
                              sessionId: await owner.liveSessionId(),
                            ),
                          );
                          final rows = parseReferenceCompletions(result);
                          return rows.isEmpty
                              ? starterSuggestions(query)
                              : rows;
                        },
                      ),
                    ),
                  ),
                  if (!isParkedAutomotive && _voiceComposer.listening)
                    VoiceComposerIndicator(
                      controller: _voiceComposer,
                      onStop: () => unawaited(_voiceComposer.stop()),
                      onCancel: () => unawaited(_voiceComposer.cancel()),
                    )
                  else if (!isParkedAutomotive &&
                      _voiceComposer.paused &&
                      _liveEngine?.active != true)
                    VoiceComposerPausedIndicator(
                      enabled:
                          !_startingDictation &&
                          !_voiceComposer.starting &&
                          !_voiceComposer.releasing,
                      onContinue: () => unawaited(_startDictation()),
                      onDismiss: _voiceComposer.clearPaused,
                    ),
                ],
                editor: SendOnEnter(
                  enabled:
                      !_listening &&
                      !_startingDictation &&
                      !_voiceComposer.starting &&
                      (_input.text.trim().isNotEmpty ||
                          (_drafts.isEmpty && chat.queued.isNotEmpty)),
                  onNavigate: (event) =>
                      !chat.draftOwnerCurrent ||
                          !_draftWriter.isCurrent ||
                          _drafts.isNotEmpty ||
                          _listening
                      ? KeyEventResult.ignored
                      : _promptRecall.handle(
                          event,
                          _input,
                          () => chat.items
                              .whereType<NgUserItem>()
                              .where(
                                (item) => !item.pending && item.failure == null,
                              )
                              .map((item) => item.text),
                        ),
                  onSend: () => unawaited(_send()),
                  child: OsFileDropTarget(
                    onFiles: (files) => unawaited(_acceptOsFiles(files)),
                    child: ClipboardAttachmentPaste(
                      owner: chat,
                      onAttachment: _acceptClipboard,
                      child: ComposerDropSurface(
                        onDrop: (drag) => unawaited(_acceptDrop(drag)),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: ngComposerEditorMaxHeight(box.maxHeight),
                          ),
                          child: ChatPresenceComposer(
                            builder: (_, input) => TextField(
                              key: const ValueKey('ng-composer-field'),
                              onChanged: (_) => input(),
                              controller: _input,
                              contextMenuBuilder:
                                  ClipboardAttachmentPaste.contextMenuBuilder,
                              focusNode: _focus,
                              contentInsertionConfiguration:
                                  composerImageInsertion(_acceptImageBytes),
                              inputFormatters: [
                                // Detects a paste only; it is handled after the
                                // text is committed ([_onDraftEdit]), never from
                                // here.
                                TextInputFormatter.withFunction((
                                  oldValue,
                                  newValue,
                                ) {
                                  final selection = oldValue.selection;
                                  if (!selection.isValid) return newValue;
                                  _pendingPaste = PastedChunk.detect(
                                    oldValue.text,
                                    selection.start,
                                    selection.end,
                                    newValue.text,
                                  );
                                  return newValue;
                                }),
                              ],
                              onTap: () {
                                // Android can hide the keyboard with Back while
                                // this node retains focus. Explicitly show it on
                                // every composer tap.
                                _focus.requestFocus();
                                unawaited(
                                  SystemChannels.textInput.invokeMethod<void>(
                                    'TextInput.show',
                                  ),
                                );
                              },
                              minLines: 1,
                              maxLines: 8,
                              textCapitalization: TextCapitalization.sentences,
                              style: NgType.body.copyWith(color: c.text),
                              decoration: InputDecoration(
                                hintText: _listening
                                    ? ngL.ng_listening
                                    : chat.running
                                    ? ngL.ng_steer_or_queue_a_message
                                    : ngL.ng_message_hermes,
                                // One line: at large text a wrapped hint made
                                // an empty composer two lines tall.
                                hintMaxLines: 1,
                                hintStyle: NgType.body.copyWith(
                                  color: c.textMuted,
                                ),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  6,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                actions: Row(
                  children: [
                    IconButton(
                      tooltip: ngL.ng_attach,
                      icon: Icon(Icons.add_circle_outline, color: c.text2),
                      onPressed: _preparing ? null : _attach,
                    ),
                    // The model pill may grow into the row's available width;
                    // its text only truncates when that real limit is reached.
                    // Align keeps shorter names left of the trailing controls.
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: NgPill(
                          key: const ValueKey('ng-model-picker'),
                          modelLabel,
                          leading: NgProviderLogo(
                            provider: chat.provider ?? '',
                            model: chat.model,
                            size: 12,
                          ),
                          onTap: () => showNgModelSheet(context, chat),
                        ),
                      ),
                    ),
                    if (_liveEngine case final live? when live.active) ...[
                      VoiceLiveInlineControls(
                        engine: live,
                        compact: MediaQuery.sizeOf(context).width < 480,
                        onToggleMute: _toggleLiveMute,
                        onInterrupt: _interruptLiveVoice,
                        onStop: () => unawaited(_stopLiveVoice()),
                      ),
                      if (hasText)
                        IconButton.filled(
                          tooltip: ngL.ng_send,
                          style: IconButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            disabledBackgroundColor: c.surface3,
                          ),
                          icon: const Icon(Icons.arrow_upward_rounded),
                          onPressed: canSend ? _send : null,
                        ),
                    ] else ...[
                      if (!isParkedAutomotive)
                        IconButton(
                          tooltip: _listening
                              ? ngL.ng_stop_dictation
                              : ngL.ng_dictate,
                          icon: Icon(
                            _listening ? Icons.mic : Icons.mic_none,
                            color: _listening ? c.accent : c.text2,
                          ),
                          onPressed:
                              _startingDictation ||
                                  (!_listening &&
                                      (_voiceComposer.starting ||
                                          _voiceComposer.releasing))
                              ? null
                              : _toggleDictation,
                        ),
                      if (!isParkedAutomotive &&
                          _voiceMode.hasStatus &&
                          !chat.running &&
                          !hasText &&
                          !_listening &&
                          !_voiceComposer.starting &&
                          !_voiceComposer.releasing)
                        // Long-press sheet also as a semantics
                        // long-press action on the button node
                        // (WCAG 2.5.1/4.1.2), same handler.
                        Semantics(
                          hint: ngL.voice_engine_title,
                          onLongPress: () => unawaited(
                            showVoiceEngineSheet(
                              context,
                              controller: _voiceMode,
                            ),
                          ),
                          child: GestureDetector(
                            onLongPress: () => unawaited(
                              showVoiceEngineSheet(
                                context,
                                controller: _voiceMode,
                              ),
                            ),
                            child: IconButton(
                              key: const ValueKey('voice-live-start'),
                              tooltip: ngL.voice_live_start,
                              icon: Icon(
                                Icons.graphic_eq,
                                color: _voiceMode.effectiveMode == 'gpt-live'
                                    ? c.accent
                                    : c.text2,
                              ),
                              onPressed: () =>
                                  unawaited(_startVoiceConversation()),
                            ),
                          ),
                        ),
                      if (chat.running && !hasText)
                        IconButton.filled(
                          tooltip: ngL.ng_stop,
                          style: IconButton.styleFrom(
                            backgroundColor: c.inverse,
                            foregroundColor: c.onInverse,
                          ),
                          icon: const Icon(Icons.stop_rounded),
                          onPressed: chat.stop,
                        )
                      else
                        IconButton.filled(
                          tooltip: ngL.ng_send,
                          style: IconButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            disabledBackgroundColor: c.surface3,
                          ),
                          icon: const Icon(Icons.arrow_upward_rounded),
                          onPressed: canSend ? _send : null,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The composer's rows within [maxHeight], the space the strip under the
  /// transcript left it (the keyboard is already off it). The send row
  /// always shows; the editor (bounded by [ngComposerEditorMaxHeight] where
  /// it is built) scrolls inside; the rows above it (chips, status, completions) share
  /// what is left and scroll, the row nearest the editor in view first.
  Widget _composerColumn(
    double maxHeight, {
    required List<Widget> extras,
    required Widget editor,
    required Widget actions,
  }) {
    if (!maxHeight.isFinite) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [...extras, editor, actions],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (extras.isNotEmpty)
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('ng-composer-extras'),
              reverse: true,
              child: Column(mainAxisSize: MainAxisSize.min, children: extras),
            ),
          ),
        editor,
        actions,
      ],
    );
  }

  static String _shortModel(String model) {
    final slash = model.lastIndexOf('/');
    return slash >= 0 ? model.substring(slash + 1) : model;
  }
}

/// A background result or runtime notice, collapsed to one line. Tap to
/// read the whole message; long-press copies it.
class _SystemCard extends StatefulWidget {
  const _SystemCard({required this.item});

  final NgSystemItem item;

  @override
  State<_SystemCard> createState() => _SystemCardState();
}

class _SystemCardState extends State<_SystemCard> {
  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final item = widget.item;
    final (icon, title) = switch (item.kind) {
      NgSystemKind.task => (Icons.task_alt, ngL.ng_background_task_finished),
      NgSystemKind.process => (
        Icons.terminal,
        ngL.ng_background_process_finished,
      ),
      NgSystemKind.note => (Icons.info_outline, ngL.ng_system_message),
      NgSystemKind.summary => (Icons.summarize_outlined, ngL.ng_summary),
    };
    final tint = item.hasIssues ? c.warning : c.text3;
    final preview = item.preview;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // One named button node: title, time, preview, expanded
      // state, copy hint for the long-press (WCAG 1.3.1/4.1.2).
      // The expanded body stays its own readable node.
      child: Semantics(
        button: true,
        expanded: item.expanded,
        label: [
          title,
          if (item.time != null) ngStamp(context, item.time!),
          if (!item.expanded && preview.isNotEmpty) preview,
        ].join(' · '),
        hint: ngL.ng_copy,
        child: Material(
          color: c.surface2,
          borderRadius: BorderRadius.circular(NgRadii.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => item.expanded = !item.expanded),
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: item.body));
              ngToast(context, ngL.ng_copied);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          Icon(icon, size: 16, color: tint),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NgType.label.copyWith(color: c.text2),
                            ),
                          ),
                          if (item.time != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                ngStamp(context, item.time!),
                                style: NgType.caption.copyWith(
                                  color: c.textMuted,
                                ),
                              ),
                            ),
                          Icon(
                            item.expanded
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 18,
                            color: c.text3,
                          ),
                        ],
                      ),
                    ),
                    if (!item.expanded && preview.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24, right: 8),
                          child: Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.caption.copyWith(color: c.text3),
                          ),
                        ),
                      ),
                    ],
                    if (item.expanded) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        ngCapShown(item.body),
                        style: NgType.caption.copyWith(
                          color: c.text2,
                          fontFamily: NgType.mono,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A `/command` run on the gateway: the command, then its output (or why it
/// failed). Open when it arrives; tap folds it, long-press copies the output.
class _CommandCard extends StatefulWidget {
  const _CommandCard({required this.item});

  final NgCommandItem item;

  @override
  State<_CommandCard> createState() => _CommandCardState();
}

class _CommandCardState extends State<_CommandCard> {
  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final item = widget.item;
    final output = item.output;
    final hasOutput = output.isNotEmpty;
    final tint = item.failed ? c.danger : c.text3;
    final bodyStyle = NgType.caption.copyWith(
      color: item.failed ? c.danger : c.text2,
      fontFamily: NgType.mono,
      height: 1.45,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // Named button node: command, running/failed in words,
      // expanded state, copy hint (WCAG 1.3.1/1.4.1/4.1.2).
      // The expanded output stays its own readable node.
      child: Semantics(
        button: hasOutput,
        expanded: hasOutput ? item.expanded : null,
        label: [
          item.command,
          if (item.running) ngL.ng_running,
          if (item.failed) ngL.ng_subagent_failed,
          ngL.ng_slash_command_output,
        ].join(' · '),
        hint: hasOutput ? ngL.ng_copy : null,
        child: Material(
          key: const ValueKey('ng-command-card'),
          color: c.surface2,
          borderRadius: BorderRadius.circular(NgRadii.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: hasOutput
                ? () => setState(() => item.expanded = !item.expanded)
                : null,
            onLongPress: hasOutput
                ? () {
                    Clipboard.setData(ClipboardData(text: output));
                    ngToast(context, ngL.ng_copied);
                  }
                : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          Icon(
                            item.failed ? Icons.error_outline : Icons.terminal,
                            size: 16,
                            color: tint,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.command,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NgType.label.copyWith(
                                color: c.text2,
                                fontFamily: NgType.mono,
                              ),
                            ),
                          ),
                          if (item.running)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: c.accent,
                                  semanticsLabel: ngL.ng_slash_command_running,
                                ),
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                ngStamp(context, item.time),
                                style: NgType.caption.copyWith(
                                  color: c.textMuted,
                                ),
                              ),
                            ),
                          if (hasOutput)
                            Icon(
                              item.expanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
                              color: c.text3,
                            ),
                        ],
                      ),
                    ),
                    if (hasOutput && item.expanded) ...[
                      const SizedBox(height: 8),
                      SelectableText(ngCapShown(output), style: bodyStyle),
                    ] else if (hasOutput) ...[
                      const SizedBox(height: 4),
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 24, right: 8),
                          child: Text(
                            output,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: bodyStyle,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({
    required this.item,
    required this.files,
    required this.filesIdentity,
    this.onRetry,
    this.onEdit,
    this.onRestore,
  });
  final NgUserItem item;
  final RemoteFilesDataSource Function() files;
  final Object filesIdentity;
  final VoidCallback? onRetry;
  final VoidCallback? onEdit;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return transcriptDirection(
      context,
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4, left: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (item.steered)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 4),
                child: Text(
                  ngL.ng_steered,
                  style: NgType.caption.copyWith(color: c.text3),
                ),
              ),
            if (item.text.isNotEmpty)
              // Copy must not be touch-long-press only (WCAG 2.5.1 /
              // 4.1.2): expose the same copy as a semantics
              // long-press action with a hint, merged into the
              // bubble's own node so label+hint+action read as one.
              // Same clipboard text (uncapped) and toast as the
              // gesture path.
              MergeSemantics(
                child: Semantics(
                  // Pending must not be opacity-only (WCAG 1.4.1 /
                  // 4.1.2): the status rides the bubble's own node
                  // as its value, beside the copy hint. The visible
                  // caption below says the same for sighted users.
                  value: item.pending ? ngL.task_status_pending : null,
                  hint: ngL.copy_message,
                  onLongPress: () {
                    Clipboard.setData(ClipboardData(text: item.text));
                    ngToast(context, ngL.ng_copied);
                  },
                  child: GestureDetector(
                    onLongPress: () {
                      Clipboard.setData(ClipboardData(text: item.text));
                      ngToast(context, ngL.ng_copied);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: userBubbleFill(context, c.userBubble),
                        borderRadius: BorderRadius.circular(NgRadii.lg),
                      ),
                      child: transcriptBody(
                        SelectableText(
                          ngCapShown(item.text),
                          style: chatTypeface(
                            context,
                            NgType.body.copyWith(
                              color: c.onUserBubble.withValues(
                                alpha: item.pending ? 0.6 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // Pending caption where the footer time would sit (the
            // footer is hidden while pending): dimmed text alone
            // must not be the only signal (WCAG 1.4.1). Excluded
            // from semantics when the bubble node already carries
            // it as value, so it is not read twice; kept readable
            // for an attachment-only pending item with no bubble.
            if (item.pending)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 4),
                child: item.text.isNotEmpty
                    ? ExcludeSemantics(
                        child: Text(
                          ngL.task_status_pending,
                          key: const ValueKey('ng-user-pending'),
                          style: NgType.caption.copyWith(color: c.text3),
                        ),
                      )
                    : Text(
                        ngL.task_status_pending,
                        key: const ValueKey('ng-user-pending'),
                        style: NgType.caption.copyWith(color: c.text3),
                      ),
              ),
            if (item.attachments.isEmpty && item.files.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    for (final f in item.files)
                      NgPill(f, icon: Icons.attach_file),
                  ],
                ),
              ),
            if (item.attachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    for (final a in item.attachments)
                      NgPill(
                        a.uploadProgress == null
                            ? a.name
                            : ngL.ng_rel_chat_attachment_progress(
                                a.name,
                                ngL.ng_uploading_percent(
                                  (a.uploadProgress! * 100).round(),
                                ),
                              ),
                        icon: a.status == AttachmentDraftStatus.failed
                            ? Icons.error_outline
                            : a.kind == AttachmentDraftKind.image
                            ? Icons.image_outlined
                            : Icons.attach_file,
                        tone: a.status == AttachmentDraftStatus.failed
                            ? NgTone.danger
                            : NgTone.neutral,
                      ),
                  ],
                ),
              ),
            for (final ref in {
              for (final ref in audioPromptFileRefs(
                item.fileReferenceText ?? item.text,
              ))
                ref.path: ref,
              for (final attachment in item.attachments)
                for (final ref in audioPromptFileRefs(attachment.refText ?? ''))
                  ref.path: ref,
            }.values)
              MediaArtifactCard(
                key: ValueKey((filesIdentity, ref.path)),
                ref: ref,
                filesClient: files,
                sourceIdentity: filesIdentity,
              ),
            // One footer line: the history actions sit to the left of the
            // time, not stacked underneath it. A narrow screen or large text
            // wraps the line, and the time stays last.
            if (onEdit != null ||
                onRestore != null ||
                (item.time != null && !item.pending))
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 4),
                child: Wrap(
                  key: const ValueKey('ng-user-footer'),
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    if (onEdit != null)
                      TextButton(
                        key: const Key('ng-user-edit'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: onEdit,
                        child: Text(ngL.ng_edit_and_resend),
                      ),
                    if (onRestore != null)
                      TextButton(
                        key: const Key('ng-user-restore'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: onRestore,
                        child: Text(ngL.ng_restore_turn_confirm),
                      ),
                    if (item.time != null && !item.pending)
                      Text(
                        ngStamp(context, item.time!),
                        key: const ValueKey('ng-user-time'),
                        style: NgType.caption.copyWith(color: c.textMuted),
                      ),
                  ],
                ),
              ),
            MessageReaction(messageId: item.key),
            if (item.failure != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      // Send failure announced, not red text only
                      // (WCAG 4.1.3/1.4.1); retry keeps its node.
                      child: Semantics(
                        container: true,
                        liveRegion: true,
                        label: ngL.ng_not_sent(item.failure ?? ''),
                        child: ExcludeSemantics(
                          child: Text(
                            ngL.ng_not_sent(item.failure ?? ''),
                            style: NgType.caption.copyWith(color: c.danger),
                          ),
                        ),
                      ),
                    ),
                    if (onRetry != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: onRetry,
                        child: Text(ngL.ng_retry),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Characters of a prompt or system body shown inline; long-press copy
/// still takes the whole text.
const ngShownChars = 20000;

String ngCapShown(String text) => text.length <= ngShownChars
    ? text
    : '${text.substring(0, ngShownChars)}\n…';

/// Splits long Markdown prose at paragraph breaks into chunks of roughly
/// [target] characters, so a long reply lays out and re-parses piecewise.
/// It only breaks before an unindented line, keeping list continuations
/// and indented code with their item. Short text stays whole.
@visibleForTesting
List<String> ngMarkdownChunks(String text, {int target = 1500}) {
  if (text.length <= target * 2) return [text];
  final out = <String>[];
  final parts = text.split('\n\n');
  final buffer = StringBuffer();
  for (final part in parts) {
    final breakable =
        buffer.length >= target &&
        part.isNotEmpty &&
        !part.startsWith(' ') &&
        !part.startsWith('\t');
    if (breakable) {
      out.add(buffer.toString());
      buffer.clear();
    }
    if (buffer.isNotEmpty) buffer.write('\n\n');
    buffer.write(part);
  }
  if (buffer.isNotEmpty) out.add(buffer.toString());
  return out;
}

class _AssistantBlock extends StatefulWidget {
  const _AssistantBlock({
    required this.item,
    required this.last,
    required this.files,
    required this.filesIdentity,
    required this.readAloud,
    this.readHtml,
    this.onIntent,
    this.onRetry,
    this.onOpenSession,
  });
  final WidgetHtmlReader? readHtml;
  final Future<void> Function(String prompt)? onIntent;
  final NgAssistantItem item;

  /// Opens a files client for this chat, for `MEDIA:` deliveries.
  final RemoteFilesDataSource Function() files;
  final Object filesIdentity;
  final bool last;
  final VoidCallback? onRetry;

  /// The chat list's own session opener, for tapped session links; null
  /// pushes a chat on the same connection and profile instead.
  final void Function(String sessionId, {String? title})? onOpenSession;

  /// Shared transcript playback: this reply's row shows Stop while it reads.
  final NgReadAloud readAloud;

  @override
  State<_AssistantBlock> createState() => _AssistantBlockState();
}

class _AssistantBlockState extends State<_AssistantBlock> {
  final _previewOwner = GlobalKey<InlineMediaPreviewOwner>();
  bool _showThinking = verboseModeEnabled.value;
  bool _showTools = verboseModeEnabled.value;

  void _onVerboseChanged() {
    if (!mounted) return;
    setState(() {
      _showThinking = verboseModeEnabled.value;
      _showTools = verboseModeEnabled.value;
    });
  }

  @override
  void initState() {
    super.initState();
    verboseModeEnabled.addListener(_onVerboseChanged);
  }

  @override
  void dispose() {
    verboseModeEnabled.removeListener(_onVerboseChanged);
    super.dispose();
  }

  /// Rendered content by source text. Returning the same widget lets Flutter
  /// skip it, so typing, the turn timer and streamed tokens re-parse only
  /// the block that changed instead of the whole transcript.
  final Map<String, Widget> _prose = {};
  int? _proseLook;

  /// The reply text with the agent's `MEDIA:/path` deliveries as file cards
  /// (download, open, share), like the classic chat. Mid-line refs and
  /// Markdown links to delivered files stay links that open the same card.
  /// [text] draws one message of the reply instead of all of it; the caller
  /// then passes [keep], collects what each message used, and prunes the
  /// cache itself.
  List<Widget> _content(
    NgColors c,
    NgAssistantItem item,
    bool sessionLinks, {
    String? text,
    Set<String>? keep,
  }) {
    final isFinal = !item.open;
    // Theme.of can hand back an equal but new ThemeData on each build, so
    // the cache keys on what the style sheet below reads.
    final theme = Theme.of(context);
    final reading = ReadingControls.maybeOf(context);
    final look = Object.hash(
      theme.brightness,
      theme.textTheme.bodyMedium,
      c.text,
      c.text3,
      c.accentText,
      c.well,
      c.stroke,
      c.strokeStrong,
      reading?.chatFont,
      reading?.terminalFont,
      reading?.embedMode,
      isFinal,
      // Session-link rendering is part of the look: toggling the switch
      // invalidates cached prose so chips appear/disappear live.
      sessionLinks,
    );
    if (look != _proseLook) {
      _prose.clear();
      _proseLook = look;
    }
    final used = keep ?? <String>{};
    Widget parse(String text) => MarkdownBody(
      data: text,
      // `@session:<id>` chips become conduit session links only while the
      // session-links switch is on; off leaves them plain text.
      inlineSyntaxes: sessionLinks ? [NgSessionChipSyntax()] : null,
      // Plain text inside the reply's one SelectionArea so a drag can run
      // across paragraphs and code fences; a SelectableText here would be
      // its own island and confine the selection to a single block.
      selectable: false,
      // Remote images follow Inline Embeds, as in Classic: a link when Off,
      // a placeholder until Load or Always allow when Ask, the image (https
      // only, capped) when Always or allowed.
      sizedImageBuilder: (image) => externalEmbed(
        context,
        uri: '${image.uri}',
        alt: image.alt ?? image.title,
        blocked: Text(
          image.alt ?? image.title ?? '',
          style: NgType.body.copyWith(color: c.text3),
        ),
        linkColor: c.accentText,
      ),
      onTapLink: (_, href, _) {
        final sessionLink = ngParseSessionLink(href);
        if (sessionLink != null) {
          // Inert while the switch is off; on, opens on this chat's own
          // connection and profile only (never switches either).
          if (sessionLinks) {
            unawaited(
              ngOpenSessionLink(
                context,
                sessionLink,
                open: widget.onOpenSession,
              ),
            );
          }
          return;
        }
        if (href != null && href.startsWith('conduit:')) return;
        if (_openDelivered(href)) return;
        // Web links only: handing any other scheme to the system makes
        // Windows offer the Store ("get an app to open this link").
        unawaited(openMarkdownWebLink(context, href));
      },
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: chatTypeface(context, NgType.body.copyWith(color: c.text)),
        listBullet: NgType.body.copyWith(color: c.text),
        h1: NgType.title.copyWith(color: c.text),
        h2: NgType.heading.copyWith(color: c.text, fontSize: 18),
        h3: NgType.heading.copyWith(color: c.text),
        code: terminalTypeface(
          context,
          NgType.code.copyWith(color: c.text, backgroundColor: c.well),
        ),
        codeblockDecoration: BoxDecoration(
          color: c.well,
          borderRadius: BorderRadius.circular(NgRadii.md),
          border: Border.all(color: c.stroke),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.strokeStrong, width: 3)),
        ),
        a: NgType.body.copyWith(color: c.accentText),
        tableBorder: TableBorder.all(color: c.stroke),
      ),
    );
    Widget cached(String text) {
      used.add(text);
      return _prose.putIfAbsent(
        text,
        () => transcriptEmbeds(
          context,
          text,
          transcriptBody(parse(text)),
          complete: isFinal,
        ),
      );
    }

    Widget codeBlock(String text) {
      used.add(text);
      return _prose.putIfAbsent(text, () {
        final fence = ngCodeFenceParts(text);
        return MarkdownCodeBlock(
          code: fence.code,
          language: fence.language,
          selectable: false,
          // A labelled Copy button: one obvious tap on a phone, no need to
          // discover the icon or drag a selection across the fence (#288).
          showCopyLabel: true,
        );
      });
    }

    Widget prose(String text) {
      final chunks = ngMarkdownChunks(text);
      if (chunks.length == 1) return cached(text);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final chunk in chunks) cached(chunk)],
      );
    }

    Widget card(MediaTagRef ref, Object slot) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MediaArtifactCard(
        key: ValueKey((widget.filesIdentity, ref.path, slot)),
        ref: ref,
        filesClient: widget.files,
        sourceIdentity: widget.filesIdentity,
      ),
    );

    text ??= item.text;
    final out = <Widget>[];
    final cardPaths = <String>{};
    final seen = <String, int>{};
    for (final (block, code) in ngSplitCodeFences(text)) {
      if (code) {
        final fence = ngCodeFenceParts(block);
        out.add(
          RichFence(
            language: fence.language,
            code: fence.code,
            corpus: text,
            fallback: codeBlock(block),
            readHtml: widget.readHtml,
            onIntent: widget.onIntent,
          ),
        );
        continue;
      }
      final segments = splitMediaTags(block, isFinal: isFinal);
      if (!segments.any((s) => s.isMedia)) {
        out.addAll(
          richProseWidgets(
            text: inlineMediaTagsAsLinks(block, isFinal: isFinal),
            markdown: (chunk) => prose(chunk),
            readHtml: widget.readHtml,
            onIntent: widget.onIntent,
          ),
        );
        continue;
      }
      for (final segment in segments) {
        final media = segment.media;
        if (media != null) {
          cardPaths.add(media.path);
          final n = seen.update(media.path, (v) => v + 1, ifAbsent: () => 0);
          out.add(card(media, n));
        } else if (segment.text.trim().isNotEmpty) {
          out.addAll(
            richProseWidgets(
              text: inlineMediaTagsAsLinks(segment.text, isFinal: isFinal),
              markdown: (chunk) => prose(chunk),
              readHtml: widget.readHtml,
              onIntent: widget.onIntent,
            ),
          );
        }
      }
    }
    // Markdown links to host files the agent delivered, once each.
    for (final ref in extractMarkdownFileRefs(text, isFinal: isFinal)) {
      if (cardPaths.add(ref.path)) out.add(card(ref, 'link'));
    }
    if (keep == null) _prose.removeWhere((key, _) => !used.contains(key));
    return out;
  }

  /// A tapped link to a delivered file opens its card in a sheet.
  bool _openDelivered(String? href) {
    final path = href == null ? null : deliveredFilePathFromHref(href);
    if (path == null) return false;
    unawaited(
      openMediaFilePreview(
        context: context,
        filesClient: widget.files,
        ref: MediaTagRef(path: path),
        sourceIdentity: widget.filesIdentity,
        owner: _previewOwner.currentState,
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) => InlineMediaPreviewScope(
    key: _previewOwner,
    filesClient: widget.files,
    sourceIdentity: widget.filesIdentity,
    references: extractDeliveredFileRefs(
      widget.item.text,
      isFinal: !widget.item.open,
    ),
    builder: (context) => ValueListenableBuilder<bool>(
      valueListenable: nextGenSessionLinksInChat,
      builder: (context, sessionLinks, _) => ValueListenableBuilder<bool>(
        valueListenable: nextGenSeparateReplyBubbles,
        builder: (context, separateBubbles, _) =>
            _build(context, sessionLinks, separateBubbles),
      ),
    ),
  );

  Widget _build(BuildContext context, bool sessionLinks, bool separateBubbles) {
    final c = NgColors.of(context);
    final item = widget.item;
    final tools = item.tools;
    final runningTool = tools.where((t) => t.running).lastOrNull;
    final reading = widget.readAloud.isReading(item.key);
    final paused = reading && widget.readAloud.paused;
    // A reply that thought or used tools keeps its row; a `[SILENT]`
    // answer only hides its text and actions (#540, upstream e372d6c7),
    // in either bubble layout. A silent row with neither is suppressed
    // upstream of here (_ngSilentRowSuppressed in the transcript list).
    final silent = _ngSilentSpeechSuppressed(item);
    final showText = item.text.isNotEmpty && !silent;
    final bubbles = separateBubbles
        ? _replyBubbles(c, item, sessionLinks, hideText: silent)
        : null;
    return transcriptDirection(
      context,
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.reasoning.trim().isNotEmpty)
              _Disclosure(
                icon: Icons.psychology_outlined,
                label: item.open && item.text.isEmpty
                    ? ngL.ng_thinking
                    : ngL.ng_thought,
                open: _showThinking,
                onTap: () => setState(() => _showThinking = !_showThinking),
                child: Text(
                  item.reasoning.trim(),
                  style: NgType.bodySmall.copyWith(color: c.text3),
                ),
              ),
            if (bubbles != null) ...bubbles.children,
            if (bubbles == null && tools.isNotEmpty)
              _Disclosure(
                icon: Icons.build_outlined,
                label: runningTool != null
                    ? runningTool.detail == null
                          ? runningTool.name
                          : ngL.ng_rel_chat_tool_detail(
                              runningTool.name,
                              runningTool.detail!,
                            )
                    : tools.length == 1
                    ? ngL.ng_used(tools.first.name)
                    : ngL.ng_used_tools(tools.length),
                busy: runningTool != null,
                open: _showTools,
                onTap: () => setState(() => _showTools = !_showTools),
                child: Column(
                  children: [for (final t in tools) _ToolRow(tool: t)],
                ),
              ),
            if (bubbles == null && showText)
              // One SelectionArea spans the whole reply so a single drag can
              // select across paragraphs, lists and code fences — as much of
              // the response as the user wants, not just one block.
              SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: _content(c, item, sessionLinks),
                ),
              ),
            if (!item.open && showText)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ActionIcon(
                      icon: Icons.copy_rounded,
                      tooltip: ngL.ng_copy,
                      onTap: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: bubbles?.lastMessage ?? item.text,
                          ),
                        );
                        ngToast(context, ngL.ng_copied);
                      },
                    ),
                    if (!isParkedAutomotive &&
                        reading &&
                        !ngIsSilentText(item.text) &&
                        widget.readAloud.canPause)
                      _ActionIcon(
                        key: const ValueKey('ng-read-aloud-pause'),
                        fullTarget: true,
                        icon: paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        tooltip: paused ? ngL.ng_resume : ngL.ng_pause,
                        onTap: () {
                          if (paused) {
                            unawaited(widget.readAloud.resume());
                          } else {
                            unawaited(widget.readAloud.pause());
                          }
                        },
                      ),
                    if (!isParkedAutomotive && !ngIsSilentText(item.text))
                      _ActionIcon(
                        icon: reading
                            ? Icons.stop_circle_outlined
                            : Icons.volume_up_outlined,
                        tooltip: reading ? ngL.ng_stop : ngL.ng_read_aloud,
                        onTap: () {
                          if (reading) {
                            unawaited(widget.readAloud.stop());
                          } else {
                            unawaited(
                              widget.readAloud.read(item.key, item.text),
                            );
                          }
                        },
                      ),
                    _ActionIcon(
                      icon: Icons.flag_outlined,
                      tooltip: ngL.report_ai_output,
                      onTap: reportAresAiOutput,
                    ),
                    if (widget.onRetry != null)
                      _ActionIcon(
                        icon: Icons.refresh_rounded,
                        tooltip: ngL.ng_retry,
                        onTap: widget.onRetry!,
                      ),
                    if (bubbles != null) _ReplyOverflow(text: item.text),
                    if (item.outputTokens != null && item.outputTokens! > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          ngL.ng_models_token_count(
                            ngCompactNumber(item.outputTokens!),
                          ),
                          style: NgType.caption.copyWith(color: c.textMuted),
                        ),
                      ),
                    if (item.time != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          ngStamp(context, item.time!),
                          key: const ValueKey('ng-reply-time'),
                          style: NgType.caption.copyWith(color: c.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
            // Integrate28: segment caption under the reply while
            // it is read aloud in segments, before the reaction
            // row, as upstream; shrinks when not reading.
            NgReadAloudSegmentCaption(
              readAloud: widget.readAloud,
              itemKey: item.key,
            ),
            if (!silent) MessageReaction(messageId: item.key),
          ],
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.fullTarget = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  /// Kept for callers; every action icon now has a 48 dp target (#541),
  /// so this is a no-op -- including the per-bubble Copy in
  /// reply_bubbles_view.dart, which passes no fullTarget and still
  /// renders 48dp. Upstream bubbles (d9b4a02a) had no such flag.
  final bool fullTarget;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return IconButton(
      tooltip: tooltip,
      // >=48dp target (WCAG 2.5.5); the glyph stays compact.
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      iconSize: 17,
      color: c.text3,
      icon: Icon(icon),
      onPressed: onTap,
    );
  }
}

class _Disclosure extends StatelessWidget {
  const _Disclosure({
    required this.icon,
    required this.label,
    required this.open,
    required this.onTap,
    required this.child,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final bool open;
  final bool busy;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Named button with expanded state (WCAG 4.1.2),
          // >=48dp target (2.5.5); icon/chevron/spinner are
          // decorative beside the label. The open body below
          // stays its own readable node.
          Semantics(
            button: true,
            expanded: open,
            label: label,
            child: InkWell(
              borderRadius: BorderRadius.circular(NgRadii.sm),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (busy)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: c.accent,
                            ),
                          )
                        else
                          Icon(icon, size: 16, color: c.text3),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.label.copyWith(color: c.text3),
                          ),
                        ),
                        Icon(
                          open ? Icons.expand_less : Icons.expand_more,
                          size: 16,
                          color: c.text3,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (open)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(NgRadii.md),
                border: Border.all(color: c.stroke),
              ),
              child: child,
            ),
        ],
      ),
    );
  }
}

class _ToolRow extends StatefulWidget {
  const _ToolRow({required this.tool});
  final NgTool tool;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final t = widget.tool;
    final detail = t.summary ?? t.detail;
    final hasBody =
        (t.input?.isNotEmpty ?? false) || (t.output?.isNotEmpty ?? false);
    final duration = t.durationSeconds != null
        ? ngL.ng_release_chat_tool_seconds(
            t.durationSeconds!.toStringAsFixed(1),
          )
        : (t.startedAt != null &&
              t.finishedAt != null &&
              t.finishedAt!.isAfter(t.startedAt!))
        ? ngL.ng_release_chat_tool_seconds(
            (t.finishedAt!.difference(t.startedAt!).inMilliseconds / 1000)
                .toStringAsFixed(1),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One named node: tool, detail, running/failed in
        // words, duration (WCAG 1.3.1/1.4.1/4.1.2); a button
        // with expanded state only when there is a body.
        Semantics(
          button: hasBody,
          expanded: hasBody ? _open : null,
          label: [
            t.name,
            if (detail != null && detail.isNotEmpty) detail,
            if (t.running) ngL.ng_running,
            if (t.failed) ngL.ng_subagent_failed,
            ?duration,
          ].join(' · '),
          child: InkWell(
            onTap: hasBody ? () => setState(() => _open = !_open) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        t.running
                            ? Icons.more_horiz
                            : t.failed
                            ? Icons.error_outline
                            : Icons.check,
                        size: 15,
                        color: t.failed ? c.danger : c.text3,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 2,
                        child: Text(
                          t.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NgType.label.copyWith(color: c.text2),
                        ),
                      ),
                      if (detail != null && detail.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.caption.copyWith(color: c.text3),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      if (t.startedAt != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            ngStamp(context, t.startedAt!, seconds: true),
                            key: const ValueKey('ng-tool-time'),
                            style: NgType.caption.copyWith(color: c.textMuted),
                          ),
                        ),
                      if (duration != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Text(
                            duration,
                            style: NgType.caption.copyWith(color: c.textMuted),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_open) ...[
          if (t.input?.isNotEmpty ?? false) _codeBlock(c, t.input!),
          if (t.output?.isNotEmpty ?? false) _codeBlock(c, t.output!),
          if (t.name == 'vision_analyze' || t.name == 'image_generate')
            InspectedImageTile(source: t.input ?? '', output: t.output),
        ],
      ],
    );
  }

  Widget _codeBlock(NgColors c, String text) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: c.well,
      borderRadius: BorderRadius.circular(NgRadii.sm),
    ),
    child: SelectableText(
      text.length > 4000 ? '${text.substring(0, 4000)}…' : text,
      style: NgType.code.copyWith(color: c.text2, fontSize: 11.5),
    ),
  );
}

/// What the agent is waiting on: approval, a question or a secret.
class _InputPanel extends StatefulWidget {
  const _InputPanel({
    required this.chat,
    required this.request,
    this.available = double.infinity,
  });
  final NgChatController chat;
  final NgInputRequest request;

  /// The chat body's height (keyboard already removed).
  final double available;

  @override
  State<_InputPanel> createState() => _InputPanelState();
}

class _InputPanelState extends State<_InputPanel> {
  final _text = TextEditingController();
  final _user = TextEditingController();
  late List<Set<String>> _picked;
  late List<TextEditingController> _answers;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant _InputPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      for (final a in _answers) {
        a.dispose();
      }
      _text.clear();
      _user.clear();
      _reset();
    }
  }

  void _reset() {
    _picked = [for (final _ in widget.request.questions) <String>{}];
    _answers = [
      for (final _ in widget.request.questions) TextEditingController(),
    ];
  }

  @override
  void dispose() {
    _text.dispose();
    _user.dispose();
    for (final a in _answers) {
      a.dispose();
    }
    super.dispose();
  }

  void _done(bool ok) {
    if (!ok && mounted) {
      ngToast(context, ngL.ng_the_gateway_connection_dropped_try_again);
    }
  }

  static String _choiceLabel(String choice) => switch (choice) {
    'once' => ngL.ng_allow_once,
    'session' => ngL.ng_allow_for_this_chat,
    'always' => ngL.ng_always_allow,
    'deny' => ngL.ng_deny,
    _ => choice,
  };

  Widget _choiceChild(String choice) {
    final grant = widget.request.request.params['kind']?.toString();
    final sandboxGrant = grant == 'access' || grant == 'network';
    if (choice != 'once' || !sandboxGrant) {
      return Text(_choiceLabel(choice));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_choiceLabel(choice)),
        Text(ngL.ng_allow_until_sandbox_off),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final r = widget.request;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(NgRadii.xl),
          border: Border.all(color: c.accent.withValues(alpha: 0.5)),
        ),
        // A share of the space above the keyboard, so the answer field
        // stays in sight while typing.
        constraints: BoxConstraints(
          maxHeight: ngAboveComposerMaxHeight(
            context,
            available: widget.available,
            fraction: 0.6,
          ),
        ),
        // The question scrolls; its buttons stay in sight under it.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        ExcludeSemantics(
                          child: Icon(
                            Icons.pan_tool_alt,
                            size: 18,
                            color: c.warning,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          // Announce that the agent is waiting (approval,
                          // question or secret) and mark the panel title
                          // as a heading for screen-reader navigation.
                          child: Semantics(
                            header: true,
                            liveRegion: true,
                            label: r.title,
                            child: ExcludeSemantics(
                              child: Text(
                                r.title,
                                style: NgType.heading.copyWith(color: c.text),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (r.body.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        r.body,
                        style: NgType.bodySmall.copyWith(color: c.text2),
                      ),
                    ],
                    if (r.command != null && r.command!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: c.well,
                          borderRadius: BorderRadius.circular(NgRadii.sm),
                        ),
                        child: SelectableText(
                          r.command!,
                          style: NgType.code.copyWith(color: c.text),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    ..._body(c, r),
                  ],
                ),
              ),
            ),
            ?_actions(c, r),
          ],
        ),
      ),
    );
  }

  /// The clarify card's Skip and Answer, kept below the scrolling questions
  /// so long options never push them out of sight.
  Widget? _actions(NgColors c, NgInputRequest r) {
    if (r.kind != NgRequestKind.clarify) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Marks where the scrolling questions end.
        Divider(height: 1, thickness: 1, color: c.stroke),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton(
              key: const ValueKey('clarify-skip'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => _done(widget.chat.cancelClarify()),
              child: Text(ngL.ng_skip),
            ),
            const Spacer(),
            FilledButton(
              key: const ValueKey('clarify-answer'),
              style: FilledButton.styleFrom(
                backgroundColor: c.accent,
                foregroundColor: c.onAccent,
                shape: const StadiumBorder(),
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => _done(
                widget.chat.answerClarify([
                  for (var i = 0; i < r.questions.length; i++)
                    _answers[i].text.trim().isNotEmpty
                        ? [_answers[i].text.trim()]
                        : _picked[i].toList(),
                ]),
              ),
              child: Text(ngL.ng_answer),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _body(NgColors c, NgInputRequest r) {
    switch (r.kind) {
      case NgRequestKind.setupBeat:
        // Drawn by SetupBeatCard instead of this panel.
        return const [];
      case NgRequestKind.approval:
        return [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in r.choices)
                choice == 'deny'
                    ? OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.danger,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () =>
                            _done(widget.chat.answerApproval(choice)),
                        child: _choiceChild(choice),
                      )
                    : FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: choice == 'once'
                              ? c.accent
                              : c.surface3,
                          foregroundColor: choice == 'once'
                              ? c.onAccent
                              : c.text,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () =>
                            _done(widget.chat.answerApproval(choice)),
                        child: _choiceChild(choice),
                      ),
            ],
          ),
        ];
      case NgRequestKind.clarify:
        return [
          for (var i = 0; i < r.questions.length; i++) ...[
            if (r.questions.length > 1 || r.questions[i].question.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  container: true,
                  header: true,
                  label: r.questions[i].question,
                  child: ExcludeSemantics(
                    child: Text(
                      r.questions[i].question,
                      style: NgType.label.copyWith(color: c.text),
                    ),
                  ),
                ),
              ),
            // One full-width row per option: long wording wraps onto as many
            // lines as it needs instead of being cut off.
            for (final (j, choice) in r.questions[i].choices.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _ClarifyChoice(
                  key: ValueKey('clarify-choice-$i-$j'),
                  label: choice,
                  selected: _picked[i].contains(choice),
                  multiSelect: r.questions[i].multiSelect,
                  onTap: () => setState(() {
                    final on = !_picked[i].contains(choice);
                    if (!r.questions[i].multiSelect) _picked[i].clear();
                    on ? _picked[i].add(choice) : _picked[i].remove(choice);
                  }),
                ),
              ),
            const SizedBox(height: 8),
            NgField(
              controller: _answers[i],
              semanticLabel: r.questions[i].question.isNotEmpty
                  ? r.questions[i].question
                  : (r.questions[i].choices.isEmpty
                        ? ngL.ng_your_answer
                        : ngL.ng_or_type_an_answer),
              hint: r.questions[i].choices.isEmpty
                  ? ngL.ng_your_answer
                  : ngL.ng_or_type_an_answer,
            ),
            const SizedBox(height: 12),
          ],
        ];
      case NgRequestKind.secret:
        return [
          // Named field (WCAG 3.3.2/4.1.2): the request title
          // is what the secret is for.
          NgField(
            controller: _text,
            semanticLabel: r.title,
            hint: r.title,
            obscure: r.masked,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => _done(widget.chat.answerValue('')),
                child: Text(ngL.ng_cancel),
              ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => _done(widget.chat.answerValue(_text.text)),
                child: Text(ngL.ng_send),
              ),
            ],
          ),
        ];
      case NgRequestKind.saveLogin:
        return [
          NgField(controller: _user, label: ngL.ng_username_or_email),
          const SizedBox(height: 10),
          NgField(controller: _text, label: ngL.ng_password, obscure: true),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => _done(widget.chat.answerSaveLogin('', '')),
                child: Text(ngL.ng_not_now),
              ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => _done(
                  widget.chat.answerSaveLogin(_user.text.trim(), _text.text),
                ),
                child: Text(ngL.ng_save),
              ),
            ],
          ),
        ];
    }
  }
}

/// One clarify option: the whole width of the card, its wording wrapped onto
/// as many lines as it needs, with a radio (one answer) or a tick box (several).
class _ClarifyChoice extends StatelessWidget {
  const _ClarifyChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.multiSelect,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool multiSelect;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final icon = multiSelect
        ? (selected ? Icons.check_box : Icons.check_box_outline_blank)
        : (selected
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked);
    return Semantics(
      button: true,
      label: label,
      checked: selected,
      selected: selected,
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.14) : c.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NgRadii.md),
          side: BorderSide(
            color: selected ? c.accent : c.stroke,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        icon,
                        size: 18,
                        color: selected ? c.accent : c.text3,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        softWrap: true,
                        style: NgType.bodySmall.copyWith(
                          color: c.text,
                          fontWeight: selected ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoListenable implements Listenable {
  const _NoListenable();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
