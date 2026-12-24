// Contract coverage for the dormant Ares v5.5.2 misc leaf modules adopted
// without callers (batch B): preference stores, settings cards/items,
// sidebar shortcut data, composer primitives, voice error sanitising, the
// image-picker recovery guard, the clarify attachment owner contract and
// the transcript history banner. Deferred siblings (prerequisites missing
// in the fork) are not imported here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/clarify_attachment_owner.dart';
import 'package:hermes_android/core/services/image_picker_recovery_guard.dart';
import 'package:hermes_android/core/services/prompt_cache_ui_preference.dart';
import 'package:hermes_android/core/services/read_aloud_preference.dart';
import 'package:hermes_android/core/services/session_source_filter_preference.dart';
import 'package:hermes_android/core/services/verbose_mode_preference.dart';
import 'package:hermes_android/core/services/voice_error_detail.dart';
import 'package:hermes_android/core/services/ws_client.dart'
    show RemoteFileAttachment;
import 'package:hermes_android/core/settings/settings_browser.dart'
    show SettingsCategory;
import 'package:hermes_android/core/widgets/read_aloud_settings_card.dart';
import 'package:hermes_android/nextgen/data/kanban_block_notice_setting.dart';
import 'package:hermes_android/nextgen/data/sidebar_attention_first_setting.dart';
import 'package:hermes_android/nextgen/data/sidebar_shortcuts.dart';
import 'package:hermes_android/nextgen/icon_scale.dart';
import 'package:hermes_android/nextgen/ui/composer_primitives.dart';
import 'package:hermes_android/nextgen/ui/icon_scale_setting.dart';
import 'package:hermes_android/nextgen/ui/kanban_block_notice_settings.dart';
import 'package:hermes_android/nextgen/ui/sidebar_attention_first_settings.dart';
import 'package:hermes_android/nextgen/ui/transcript_history_banner.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show LostDataResponse, XFile;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/dormant_import_scan.dart';
import 'support/l10n_test_utils.dart';

void _resetGlobals() {
  nextGenKanbanBlockNotice.value = true;
  nextGenSidebarAttentionFirst.value = false;
  sessionSourceFilterChanges.value = 0;
  verboseModeEnabled.value = false;
  nextGenScaleIconsWithText.value = false;
  readAloudSegmentsEnabled.value = true;
  readAloudHighlightEnabled.value = true;
  promptCacheStatusEnabled.value = true;
  promptCacheAnimationEnabled.value = true;
  nextGenSidebarShortcuts.value = ngDefaultSidebarShortcuts;
}

Future<SharedPreferences> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  setUp(_resetGlobals);
  tearDown(_resetGlobals);

  group('kanban block notice setting', () {
    test('default ON, stored OFF wins, corrupt value falls back ON', () async {
      expect(ngKanbanBlockNoticeKey, 'nextgen_kanban_block_notice');
      expect(ngKanbanBlockNoticeEnabled(await _prefs({})), isTrue);
      expect(
        ngKanbanBlockNoticeEnabled(
          await _prefs({ngKanbanBlockNoticeKey: false}),
        ),
        isFalse,
      );
      expect(
        ngKanbanBlockNoticeEnabled(
          await _prefs({ngKanbanBlockNoticeKey: 'yes'}),
        ),
        isTrue,
      );
    });

    test('set updates the notifier and persists', () async {
      final prefs = await _prefs({});
      await ngSetKanbanBlockNotice(prefs, false);
      expect(nextGenKanbanBlockNotice.value, isFalse);
      expect(prefs.getBool(ngKanbanBlockNoticeKey), isFalse);
    });

    testWidgets('settings item identity, copy and switch toggle', (
      tester,
    ) async {
      final prefs = await _prefs({});
      final item = ngKanbanBlockNoticeSettingsItem(prefs);
      final l10n = await loadTestL10n();
      expect(item.id, 'ng.chat.kanbanBlockNotice');
      expect(item.category, SettingsCategory.chat);
      expect(item.title(l10n), 'Warn when Kanban is unavailable');
      expect(
        item.summary!(l10n),
        'Show a line in chats explaining why Kanban card status is not live.',
      );
      expect(
        item.terms!(l10n),
        '${l10n.ng_more_kanban} ${l10n.ng_kanban_block_insecure}',
      );
      await tester.pumpWidget(
        testAppWithL10n(Scaffold(body: Builder(builder: item.builder))),
      );
      final tile = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('ng-kanban-block-notice-setting')),
      );
      expect(tile.value, isTrue);
      await tester.tap(
        find.byKey(const ValueKey('ng-kanban-block-notice-setting')),
      );
      await tester.pump();
      expect(nextGenKanbanBlockNotice.value, isFalse);
      expect(prefs.getBool(ngKanbanBlockNoticeKey), isFalse);
    });
  });

  group('sidebar attention-first setting', () {
    test('default OFF, stored ON wins, corrupt value falls back OFF', () async {
      expect(ngSidebarAttentionFirstKey, 'nextgen_sidebar_attention_first');
      expect(ngSidebarAttentionFirstEnabled(await _prefs({})), isFalse);
      expect(
        ngSidebarAttentionFirstEnabled(
          await _prefs({ngSidebarAttentionFirstKey: true}),
        ),
        isTrue,
      );
      expect(
        ngSidebarAttentionFirstEnabled(
          await _prefs({ngSidebarAttentionFirstKey: 1}),
        ),
        isFalse,
      );
    });

    testWidgets('settings item identity, copy and switch toggle', (
      tester,
    ) async {
      final prefs = await _prefs({});
      final item = ngSidebarAttentionFirstSettingsItem(prefs);
      final l10n = await loadTestL10n();
      expect(item.id, 'ng.chat.sidebarAttentionFirst');
      expect(item.category, SettingsCategory.chat);
      expect(item.title(l10n), 'Show chats that need you first');
      expect(
        item.summary!(l10n),
        'In the sidebar, list chats waiting for an approval or an answer '
        'first and say what each one needs.',
      );
      expect(item.terms!(l10n), '${l10n.approval_needed} ${l10n.input_needed}');
      await tester.pumpWidget(
        testAppWithL10n(Scaffold(body: Builder(builder: item.builder))),
      );
      await tester.tap(
        find.byKey(const ValueKey('ng-sidebar-attention-first-setting')),
      );
      await tester.pump();
      expect(nextGenSidebarAttentionFirst.value, isTrue);
      expect(prefs.getBool(ngSidebarAttentionFirstKey), isTrue);
    });
  });

  group('session source filter preference', () {
    test('key, trimmed deduped read, sorted save bumps the counter', () async {
      expect(
        excludedSessionSourcesKey('conn-1'),
        'excluded_session_sources_conn-1',
      );
      final prefs = await _prefs({
        'excluded_session_sources_conn-1': [' cron ', '', 'cli', 'cron'],
      });
      expect(readExcludedSessionSources(prefs, 'conn-1'), {'cron', 'cli'});
      expect(readExcludedSessionSources(prefs, 'other'), <String>{});
      await saveExcludedSessionSources(prefs, 'conn-1', {'web', 'cli'});
      expect(prefs.getStringList('excluded_session_sources_conn-1'), [
        'cli',
        'web',
      ]);
      expect(sessionSourceFilterChanges.value, 1);
      await saveExcludedSessionSources(prefs, 'conn-1', {});
      expect(
        prefs.getStringList('excluded_session_sources_conn-1'),
        <String>[],
      );
      expect(sessionSourceFilterChanges.value, 2);
    });
  });

  group('verbose mode preference', () {
    test('read hydrates the notifier, setEnabled persists', () async {
      expect(VerboseModePreferenceStore.storageKey, 'verbose_mode');
      final prefs = await _prefs({});
      expect(VerboseModePreferenceStore.read(prefs), isFalse);
      expect(verboseModeEnabled.value, isFalse);
      await VerboseModePreferenceStore.setEnabled(true, prefs: prefs);
      expect(verboseModeEnabled.value, isTrue);
      expect(prefs.getBool('verbose_mode'), isTrue);
      final stored = await _prefs({'verbose_mode': true});
      verboseModeEnabled.value = false;
      expect(VerboseModePreferenceStore.read(stored), isTrue);
      expect(verboseModeEnabled.value, isTrue);
    });

    test('load reads the mock store', () async {
      await _prefs({'verbose_mode': true});
      await VerboseModePreferenceStore.load();
      expect(verboseModeEnabled.value, isTrue);
    });
  });

  group('icon scale', () {
    test('factor clamps to 1.0..1.3 and is 1.0 when disabled', () {
      expect(kNgMinTapTarget, kMinInteractiveDimension);
      expect(NgIconScale.prefKey, 'nextgen_scale_icons_with_text');
      expect(
        NgIconScale.factorFor(const TextScaler.linear(2), enabled: false),
        1.0,
      );
      expect(
        NgIconScale.factorFor(const TextScaler.linear(1.15), enabled: true),
        closeTo(1.15, 0.0001),
      );
      expect(
        NgIconScale.factorFor(const TextScaler.linear(2), enabled: true),
        1.3,
      );
      expect(
        NgIconScale.factorFor(const TextScaler.linear(0.5), enabled: true),
        1.0,
      );
      expect(NgIconScale.factorFor(TextScaler.noScaling, enabled: true), 1.0);
    });

    test('read/load/set round-trip with corrupt fallback', () async {
      final prefs = await _prefs({NgIconScale.prefKey: 'big'});
      expect(NgIconScale.read(prefs), isFalse);
      expect(await NgIconScale.set(prefs, true), isTrue);
      expect(nextGenScaleIconsWithText.value, isTrue);
      expect(prefs.getBool(NgIconScale.prefKey), isTrue);
      nextGenScaleIconsWithText.value = false;
      NgIconScale.load(prefs);
      expect(nextGenScaleIconsWithText.value, isTrue);
    });

    testWidgets('scope publishes the factor; setting switch toggles', (
      tester,
    ) async {
      final prefs = await _prefs({});
      nextGenScaleIconsWithText.value = true;
      double? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.2)),
            child: NgIconScaleScope(
              child: Builder(
                builder: (context) {
                  captured = NgIconScale.size(context, 20);
                  return NgIconScaleSetting(prefs: prefs);
                },
              ),
            ),
          ),
        ),
      );
      expect(captured, closeTo(24.0, 0.0001));
      expect(find.text('Scale icons with text size'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-scale-icons-with-text')));
      await tester.pump();
      expect(nextGenScaleIconsWithText.value, isFalse);
      expect(prefs.getBool(NgIconScale.prefKey), isFalse);
    });
  });

  group('read aloud preference + settings card', () {
    test(
      'defaults ON, corrupt falls back ON, setters are independent',
      () async {
        expect(
          ReadAloudPreferenceStore.segmentsStorageKey,
          'hermes_read_aloud_segments_enabled',
        );
        expect(
          ReadAloudPreferenceStore.highlightStorageKey,
          'hermes_read_aloud_highlight_enabled',
        );
        final prefs = await _prefs({
          ReadAloudPreferenceStore.segmentsStorageKey: 'on',
          ReadAloudPreferenceStore.highlightStorageKey: false,
        });
        ReadAloudPreferenceStore.loadFromPrefs(prefs);
        expect(readAloudSegmentsEnabled.value, isTrue);
        expect(readAloudHighlightEnabled.value, isFalse);
        await ReadAloudPreferenceStore.setSegmentsEnabled(false, prefs);
        expect(readAloudSegmentsEnabled.value, isFalse);
        expect(readAloudHighlightEnabled.value, isFalse);
        expect(
          prefs.getBool(ReadAloudPreferenceStore.segmentsStorageKey),
          isFalse,
        );
        await ReadAloudPreferenceStore.setHighlightEnabled(true, prefs);
        expect(readAloudHighlightEnabled.value, isTrue);
        expect(readAloudSegmentsEnabled.value, isFalse);
      },
    );

    testWidgets('card shows both switches and toggles persist', (tester) async {
      final prefs = await _prefs({});
      await tester.pumpWidget(
        testAppWithL10n(const Scaffold(body: ReadAloudSettingsCard())),
      );
      expect(find.text('Start speaking sooner'), findsOneWidget);
      expect(find.text('Highlight the sentence being read'), findsOneWidget);
      await tester.tap(find.byKey(ReadAloudSettingsCard.segmentsSwitchKey));
      await tester.pump();
      expect(readAloudSegmentsEnabled.value, isFalse);
      expect(readAloudHighlightEnabled.value, isTrue);
      expect(
        prefs.getBool(ReadAloudPreferenceStore.segmentsStorageKey),
        isFalse,
      );
    });
  });

  group('prompt cache UI preference', () {
    test(
      'defaults ON, corrupt falls back ON, setters are independent',
      () async {
        expect(
          PromptCacheUiPreferenceStore.statusStorageKey,
          'hermes_prompt_cache_status_enabled',
        );
        expect(
          PromptCacheUiPreferenceStore.animationStorageKey,
          'hermes_prompt_cache_animation_enabled',
        );
        final prefs = await _prefs({
          PromptCacheUiPreferenceStore.statusStorageKey: false,
          PromptCacheUiPreferenceStore.animationStorageKey: 0,
        });
        PromptCacheUiPreferenceStore.loadFromPrefs(prefs);
        expect(promptCacheStatusEnabled.value, isFalse);
        expect(promptCacheAnimationEnabled.value, isTrue);
        await PromptCacheUiPreferenceStore.setAnimationEnabled(false, prefs);
        expect(promptCacheAnimationEnabled.value, isFalse);
        expect(promptCacheStatusEnabled.value, isFalse);
        await PromptCacheUiPreferenceStore.setStatusEnabled(true, prefs);
        expect(promptCacheStatusEnabled.value, isTrue);
        expect(promptCacheAnimationEnabled.value, isFalse);
        expect(
          prefs.getBool(PromptCacheUiPreferenceStore.statusStorageKey),
          isTrue,
        );
      },
    );

    test('load reads the mock store', () async {
      await _prefs({
        PromptCacheUiPreferenceStore.statusStorageKey: false,
        PromptCacheUiPreferenceStore.animationStorageKey: false,
      });
      await PromptCacheUiPreferenceStore.load();
      expect(promptCacheStatusEnabled.value, isFalse);
      expect(promptCacheAnimationEnabled.value, isFalse);
    });
  });

  group('sidebar shortcuts data', () {
    test('normalise: null, unknown, duplicate and short lists', () {
      expect(ngSidebarShortcutsKey, 'nextgen_sidebar_shortcuts');
      expect(normaliseSidebarShortcuts(null), ngDefaultSidebarShortcuts);
      expect(normaliseSidebarShortcuts(const []), ngDefaultSidebarShortcuts);
      expect(
        normaliseSidebarShortcuts(['models', 'bogus', 'models', 'skills']),
        [
          NgSidebarShortcut.models,
          NgSidebarShortcut.insights,
          NgSidebarShortcut.capabilities,
          NgSidebarShortcut.skills,
        ],
      );
      expect(normaliseSidebarShortcuts(['agents']), [
        NgSidebarShortcut.agents,
        NgSidebarShortcut.insights,
        NgSidebarShortcut.capabilities,
        NgSidebarShortcut.discover,
      ]);
      // A slot whose default is already used takes the first unused value.
      expect(normaliseSidebarShortcuts(['insights', 'insights']), [
        NgSidebarShortcut.insights,
        NgSidebarShortcut.scheduled,
        NgSidebarShortcut.capabilities,
        NgSidebarShortcut.discover,
      ]);
    });

    test('withSidebarShortcut swaps, out-of-range slot is a no-op', () {
      expect(
        withSidebarShortcut(
          ngDefaultSidebarShortcuts,
          0,
          NgSidebarShortcut.insights,
        ),
        [
          NgSidebarShortcut.insights,
          NgSidebarShortcut.scheduled,
          NgSidebarShortcut.capabilities,
          NgSidebarShortcut.discover,
        ],
      );
      expect(
        withSidebarShortcut(
          ngDefaultSidebarShortcuts,
          2,
          NgSidebarShortcut.memory,
        ),
        [
          NgSidebarShortcut.scheduled,
          NgSidebarShortcut.insights,
          NgSidebarShortcut.memory,
          NgSidebarShortcut.discover,
        ],
      );
      expect(
        withSidebarShortcut(
          ngDefaultSidebarShortcuts,
          4,
          NgSidebarShortcut.memory,
        ),
        ngDefaultSidebarShortcuts,
      );
      expect(
        withSidebarShortcut(
          ngDefaultSidebarShortcuts,
          -1,
          NgSidebarShortcut.memory,
        ),
        ngDefaultSidebarShortcuts,
      );
    });

    test(
      'read/load/save: default removes the key, custom persists names',
      () async {
        final prefs = await _prefs({ngSidebarShortcutsKey: 'not-a-list'});
        expect(readSidebarShortcuts(prefs), ngDefaultSidebarShortcuts);
        final custom = [
          NgSidebarShortcut.models,
          NgSidebarShortcut.insights,
          NgSidebarShortcut.capabilities,
          NgSidebarShortcut.discover,
        ];
        await saveSidebarShortcuts(prefs, custom);
        expect(nextGenSidebarShortcuts.value, custom);
        expect(prefs.getStringList(ngSidebarShortcutsKey), [
          'models',
          'insights',
          'capabilities',
          'discover',
        ]);
        nextGenSidebarShortcuts.value = ngDefaultSidebarShortcuts;
        loadSidebarShortcuts(prefs);
        expect(nextGenSidebarShortcuts.value, custom);
        await saveSidebarShortcuts(prefs, ngDefaultSidebarShortcuts);
        expect(prefs.getStringList(ngSidebarShortcutsKey), isNull);
      },
    );
  });

  group('composer primitives', () {
    testWidgets('surface, attach/send buttons and decoration', (tester) async {
      var attaches = 0;
      var sends = 0;
      late InputDecoration decoration;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NgComposerSurface(
              child: Builder(
                builder: (context) {
                  decoration = ngComposerInputDecoration(context, 'Message');
                  return Row(
                    children: [
                      NgComposerAttachButton(
                        label: 'Attach',
                        onPressed: () => attaches++,
                      ),
                      NgComposerSendButton(
                        label: 'Send',
                        onPressed: () => sends++,
                      ),
                      const NgComposerSendButton(label: 'Send disabled'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(decoration.hintText, 'Message');
      expect(decoration.hintMaxLines, 1);
      expect(decoration.border, InputBorder.none);
      expect(decoration.counterText, '');
      await tester.tap(find.byTooltip('Attach'));
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(attaches, 1);
      expect(sends, 1);
      final disabled = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Send disabled'),
          matching: find.byType(IconButton),
        ),
      );
      expect(disabled.onPressed, isNull);
    });

    testWidgets('focus lease unfocuses only when still current', (
      tester,
    ) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TextField(focusNode: node)),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(node.hasFocus, isTrue);
      ComposerSendFocusLease(node).accepted(isCurrent: () => false);
      await tester.pump();
      expect(node.hasFocus, isTrue);
      ComposerSendFocusLease(node).accepted(isCurrent: () => true);
      await tester.pump();
      expect(node.hasFocus, isFalse);
    });
  });

  group('voice error detail', () {
    test('safeVoiceProviderLabel rejects URL/key shapes, truncates', () {
      expect(safeVoiceProviderLabel('ElevenLabs'), 'ElevenLabs');
      expect(safeVoiceProviderLabel('  OpenAI TTS  '), 'OpenAI TTS');
      expect(safeVoiceProviderLabel(''), 'TTS');
      expect(safeVoiceProviderLabel('https://api.example.com'), 'TTS');
      expect(safeVoiceProviderLabel('sk-abcdef'), 'TTS');
      expect(safeVoiceProviderLabel('user@host'), 'TTS');
      expect(safeVoiceProviderLabel('a/b'), 'TTS');
      expect(safeVoiceProviderLabel('!!!'), 'TTS');
      expect(safeVoiceProviderLabel('x' * 40), 'x' * 32);
      expect(safeVoiceProviderLabel('Edge (v2)+'), 'Edge (v2)+');
    });

    test('isVoiceTransportError classifies transport failures only', () {
      expect(isVoiceTransportError(http.ClientException('boom')), isTrue);
      expect(isVoiceTransportError(const SocketException('refused')), isTrue);
      expect(isVoiceTransportError(const TlsException('handshake')), isTrue);
      expect(isVoiceTransportError(const HttpException('closed')), isTrue);
      expect(isVoiceTransportError(StateError('bug')), isFalse);
      expect(isVoiceTransportError(const FormatException('bad')), isFalse);
    });

    test('sanitize removes key, URL and host; never blank; truncates', () {
      const key = 'sk_live_1234567890abcdef';
      final uri = Uri.parse('https://api.example.com/v1/tts?k=$key');
      final detail = sanitizeVoiceErrorDetail(
        http.ClientException('POST $uri failed with $key', uri),
        provider: 'ElevenLabs',
        apiKey: key,
        baseUrl: 'https://api.example.com',
        uri: uri,
      );
      expect(detail.contains(key), isFalse);
      expect(detail.contains('api.example.com'), isFalse);
      expect(detail.contains('https://'), isFalse);
      expect(detail, contains('[redacted]'));

      expect(
        sanitizeVoiceErrorDetail(TimeoutException('slow')),
        'TimeoutException',
      );
      expect(
        sanitizeVoiceErrorDetail(
          TimeoutException('slow'),
          provider: 'ElevenLabs',
        ),
        'ElevenLabs',
      );
      expect(
        sanitizeVoiceErrorDetail(const SocketException('refused')),
        'SocketException',
      );
      expect(
        sanitizeVoiceErrorDetail(StateError('secret internals')),
        'StateError',
      );
      final bare = sanitizeVoiceErrorDetail(
        http.ClientException('key sk_0123456789abcdef rejected'),
      );
      expect(bare.contains('sk_0123456789abcdef'), isFalse);
      final long = sanitizeVoiceErrorDetail(http.ClientException('e' * 300));
      expect(long.length, 160);
    });

    test('surfaced voice exception message is kept, still redacted', () {
      final detail = sanitizeVoiceErrorDetail(
        const _Surfaced('Provider quota exhausted'),
      );
      expect(detail, 'Provider quota exhausted');
    });
  });

  group('image picker recovery guard', () {
    test('marker is set during pick and cleared after', () async {
      final prefs = await _prefs({});
      String? during;
      final result = await ImagePickerRecoveryGuard.pickForClarification(
        owner: 'req-1',
        pick: () async {
          during = prefs.getString(ImagePickerRecoveryGuard.pendingClarifyKey);
          return 'picked';
        },
      );
      expect(result, 'picked');
      final marker = jsonDecode(during!) as Map<String, dynamic>;
      expect(marker['purpose'], 'clarify');
      expect(marker['owner'], 'req-1');
      expect((marker['token'] as String).length, 36);
      expect(
        prefs.getString(ImagePickerRecoveryGuard.pendingClarifyKey),
        isNull,
      );
    });

    test('clears marker even when pick throws (salvaged upstream)', () async {
      final prefs = await _prefs({});
      await expectLater(
        () => ImagePickerRecoveryGuard.pickForClarification<void>(
          owner: 'req-err:q-1',
          pick: () async => throw StateError('permission denied'),
        ),
        throwsStateError,
      );
      expect(
        prefs.getString(ImagePickerRecoveryGuard.pendingClarifyKey),
        isNull,
      );
    });

    test('recoverForComposer skips retrieval while clarify picker is active '
        '(salvaged upstream)', () async {
      await _prefs({});
      final gate = Completer<void>();
      final started = Completer<void>();
      var retrieved = false;
      final pending = ImagePickerRecoveryGuard.pickForClarification<void>(
        owner: 'req-active:q-1',
        pick: () async {
          started.complete();
          await gate.future;
        },
      );
      await started.future;
      final recovered = await ImagePickerRecoveryGuard.recoverForComposer(
        () async {
          retrieved = true;
          return LostDataResponse(file: XFile('/tmp/photo.png'));
        },
      );
      expect(recovered, isNull);
      expect(retrieved, isFalse);
      gate.complete();
      await pending;
    });

    test('a second concurrent pick is rejected', () async {
      await _prefs({});
      final gate = Completer<String>();
      final first = ImagePickerRecoveryGuard.pickForClarification(
        owner: 'req-1',
        pick: () => gate.future,
      );
      // Let the first pick record its marker and enter pick().
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        ImagePickerRecoveryGuard.pickForClarification(
          owner: 'req-2',
          pick: () async => 'nope',
        ),
        throwsStateError,
      );
      gate.complete('done');
      expect(await first, 'done');
    });

    test(
      'recover: no marker passes through, clarify marker discards',
      () async {
        final prefs = await _prefs({});
        final response = LostDataResponse(file: XFile('/tmp/a.jpg'));
        expect(
          await ImagePickerRecoveryGuard.recoverForComposer(
            () async => response,
          ),
          same(response),
        );

        const marker = '{"purpose":"clarify","owner":"req-1","token":"t"}';
        await prefs.setString(
          ImagePickerRecoveryGuard.pendingClarifyKey,
          marker,
        );
        // Empty cache is not proof: marker stays, result discarded.
        expect(
          await ImagePickerRecoveryGuard.recoverForComposer(
            () async => LostDataResponse.empty(),
          ),
          isNull,
        );
        expect(
          prefs.getString(ImagePickerRecoveryGuard.pendingClarifyKey),
          marker,
        );
        // Populated clarify result: discarded and marker cleared.
        expect(
          await ImagePickerRecoveryGuard.recoverForComposer(
            () async => response,
          ),
          isNull,
        );
        expect(
          prefs.getString(ImagePickerRecoveryGuard.pendingClarifyKey),
          isNull,
        );
      },
    );
  });

  group('clarify attachment owner', () {
    test('reference preserves refText and quotes the absolute path', () {
      const attachment = RemoteFileAttachment(
        name: 'a.png',
        path: '/data/a "quoted".png',
        refText: '@file:a.png',
        uploaded: true,
      );
      expect(
        clarifyImageReference(attachment),
        '@file:a.png\n'
        'Attached image path: "/data/a \\"quoted\\".png"\n'
        'Use vision_analyze with image_url set to this path to inspect '
        'the image.',
      );
    });

    test('blank path throws instead of fabricating a reference', () {
      const attachment = RemoteFileAttachment(
        name: 'a.png',
        path: '  ',
        refText: '@file:a.png',
        uploaded: true,
      );
      expect(() => clarifyImageReference(attachment), throwsStateError);
    });

    test('owner contract passes request/question identity through', () async {
      final owner = _FakeClarifyOwner();
      expect(
        owner.canAttachToClarify(requestId: 'r1', questionId: 'q1'),
        isTrue,
      );
      expect(
        owner.canAttachToClarify(requestId: 'r2', questionId: 'q1'),
        isFalse,
      );
      final attached = await owner.attachToClarify(
        requestId: 'r1',
        questionId: 'q1',
        name: 'a.png',
        dataUrl: 'data:image/png;base64,AA==',
      );
      expect(attached.path, '/data/a.png');
      expect(owner.lastDataUrl, 'data:image/png;base64,AA==');
    });
  });

  group('transcript history banner', () {
    testWidgets('banner copy, jump tap, loading disables', (tester) async {
      var jumps = 0;
      await tester.pumpWidget(
        testAppWithL10n(
          Scaffold(body: NgHistoryWindowBanner(onJumpToLatest: () => jumps++)),
        ),
      );
      expect(find.text('Viewing earlier history'), findsOneWidget);
      expect(find.text('Jump to latest'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-history-jump-latest')));
      await tester.pump();
      expect(jumps, 1);

      await tester.pumpWidget(
        testAppWithL10n(
          Scaffold(
            body: NgHistoryWindowBanner(
              onJumpToLatest: () => jumps++,
              loading: true,
            ),
          ),
        ),
      );
      final button = tester.widget<TextButton>(
        find.byKey(const ValueKey('ng-history-jump-latest')),
      );
      expect(button.onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('show-all labels: plain, sized, error retry, loading', (
      tester,
    ) async {
      var shows = 0;
      Future<void> pump(NgShowAllButton button) =>
          tester.pumpWidget(testAppWithL10n(Scaffold(body: button)));
      await pump(NgShowAllButton(onShowAll: () => shows++));
      expect(find.text('Show all'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-show-all-button')));
      await tester.pump();
      expect(shows, 1);

      await pump(NgShowAllButton(onShowAll: () {}, contentBytes: 2048));
      expect(find.text('Show all (2.0 KB)'), findsOneWidget);

      await pump(NgShowAllButton(onShowAll: () {}, contentBytes: 512));
      expect(find.text('Show all (512 B)'), findsOneWidget);

      await pump(NgShowAllButton(onShowAll: () {}, error: 'Network down'));
      expect(find.text('Network down'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await pump(NgShowAllButton(onShowAll: () {}, loading: true));
      expect(find.text('Loading full message…'), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-show-all-button')), findsNothing);
    });
  });

  // prompt_cache_ui_preference graduated from this dormant set in
  // integrate8 (wired end to end; see prompt_cache_status_ui_test).
  // Integrate19 graduated icon_scale + icon_scale_setting +
  // kanban_block_notice_setting + kanban_block_notice_settings
  // (wired end to end; see integrate19_test).
  // Integrate20 graduated verbose_mode_preference (wired;
  // see integrate20_test).
  group('dormant: no importer outside the adopted set', () {
    test('lib imports of adopted leaves stay inside the adopted set', () {
      const adopted = {
        'lib/core/services/session_source_filter_preference.dart',
        'lib/core/services/read_aloud_preference.dart',
        'lib/core/widgets/read_aloud_settings_card.dart',
        'lib/nextgen/data/sidebar_shortcuts.dart',
        'lib/nextgen/ui/composer_primitives.dart',
        'lib/core/services/voice_error_detail.dart',
        'lib/core/services/image_picker_recovery_guard.dart',
        'lib/core/services/clarify_attachment_owner.dart',
        'lib/nextgen/ui/transcript_history_banner.dart',
        'lib/core/services/gateway_runtime_check.dart',
        'lib/core/presentation/space_fill.dart',
        'lib/nextgen/ui/space_loading_bar.dart',
        'lib/nextgen/ui/read_aloud_segment_caption.dart',
        'lib/nextgen/ui/push_previews_settings.dart',
      };
      // Shared scan: whole-directive, comments stripped first, so
      // /* x */ import 'leaf'; and import /* ; */ 'leaf'; offend
      // exactly like a plain import (see dormant_import_scan.dart).
      final offenders = dormantImportOffenders(
        adopted: adopted,
        leafBasenames: adopted.map((p) => p.split('/').last).toSet(),
        allowedByPath: const {
          // integrate11 dormant sidebar_shortcuts_ui reads the
          // shortcut data; it has no caller itself (leaf_integrate11
          // pin).
          'lib/nextgen/ui/sidebar_shortcuts_ui.dart': {
            'sidebar_shortcuts.dart',
          },
          // integrate23 hydration wiring: NextGenPreferences.load
          // hydrates the read-aloud + sidebar-shortcut stores the
          // live UI already reads; only those two leaves may be
          // imported from it, every other leaf still offends.
          'lib/nextgen/nextgen_preferences.dart': {
            'read_aloud_preference.dart',
            'sidebar_shortcuts.dart',
          },
          // integrate23 dormant server_plugins_page leaf reads the
          // gateway runtime check; it has no caller itself
          // (integrate23 pin).
          'lib/nextgen/ui/server_plugins_page.dart': {
            'gateway_runtime_check.dart',
          },
          // integrate25 mount: read-aloud card in Settings >
          // Voice; integrate26 mount: push previews in Settings
          // > Notifications; integrate28 mount: session-source
          // filter in Settings > Chat. Only those leaves may be
          // imported from settings_page, every other leaf still
          // offends.
          'lib/nextgen/ui/settings_page.dart': {
            'read_aloud_settings_card.dart',
            'push_previews_settings.dart',
            'session_source_filter_preference.dart',
          },
          // integrate28 consumer: the sessions sidebar reads the
          // excluded sources live; only that leaf may be
          // imported from it.
          'lib/nextgen/ui/sessions_sidebar.dart': {
            'session_source_filter_preference.dart',
          },
          // integrate28 mount: read-aloud segment caption in
          // _AssistantBlock; only that leaf may be imported
          // from chat_view.
          'lib/nextgen/ui/chat_view.dart': {'read_aloud_segment_caption.dart'},
        },
      );
      expect(offenders, <String>[]);
      // integrate28 mounted leaves carry the mounted header;
      // every other adopted leaf is still dormant.
      const mounted = {
        'lib/core/services/session_source_filter_preference.dart',
        'lib/nextgen/ui/read_aloud_segment_caption.dart',
      };
      for (final path in adopted) {
        expect(File(path).existsSync(), isTrue, reason: path);
        expect(
          File(path).readAsLinesSync().first,
          startsWith(
            mounted.contains(path)
                ? '// Mounted leaf ported from Ares v5.5.2'
                : '// Dormant leaf ported from Ares v5.5.2',
          ),
          reason: path,
        );
      }
    });
  });
}

class _Surfaced implements SurfacedVoiceException {
  const _Surfaced(this.surfacedMessage);

  @override
  final String surfacedMessage;
}

class _FakeClarifyOwner implements ClarifyAttachmentOwner {
  String? lastDataUrl;

  @override
  bool canAttachToClarify({
    required String requestId,
    required String questionId,
  }) => requestId == 'r1' && questionId == 'q1';

  @override
  Future<RemoteFileAttachment> attachToClarify({
    required String requestId,
    required String questionId,
    required String name,
    required String dataUrl,
  }) async {
    lastDataUrl = dataUrl;
    return RemoteFileAttachment(
      name: name,
      path: '/data/$name',
      refText: '@file:$name',
      uploaded: true,
    );
  }
}
