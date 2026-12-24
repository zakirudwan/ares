// Integrate21: signing job isolation (fresh sign runner,
// permissions: {}, exact-name retention-1 artifacts, write only
// in publish, final artifact names unchanged), dormant leaves
// annotate trio + cloud_machines_service (lib missing 79 -> 75),
// parse tier7, a11y liveRegion error dialogs, dependabot
// fleet_ssh_fixture gomod.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

/// The job block for [job] (from its `  job:` line to the next
/// two-space job line or EOF).
String _job(String workflow, String job) {
  final start = workflow.indexOf('\n  $job:\n');
  expect(start, greaterThanOrEqualTo(0), reason: job);
  final rest = workflow.substring(start + 1);
  final next = RegExp(r'\n  [a-z][a-z0-9-]*:\n').firstMatch(rest.substring(3));
  return next == null ? rest : rest.substring(0, next.start + 3);
}

void main() {
  test('signing job isolation: sign fresh, write only in publish', () {
    const signJobs = {
      'build-apk-rust.yml': ['sign-apk'],
      'release-apk-rust.yml': ['sign-apk'],
      'release.yml': ['sign', 'automotive-sign'],
    };
    const unsignedNames = {
      'build-apk-rust.yml': ['unsigned-apk-rust'],
      'release-apk-rust.yml': ['unsigned-apk-rust-release'],
      'release.yml': ['unsigned-release', 'unsigned-automotive'],
    };
    const finalNames = {
      'build-apk-rust.yml': ['ares-apk-rust'],
      'release-apk-rust.yml': ['hermes-prime-apk-rust'],
      'release.yml': [
        'ares-play-app-bundle',
        'signed-release-apks',
        'debug-validation-apks',
        'ares-linux-x86_64',
        'ares-automotive-play-app-bundle',
      ],
    };
    for (final entry in signJobs.entries) {
      final text = _src('.github/workflows/${entry.key}');
      for (final job in entry.value) {
        final block = _job(text, job);
        expect(block, contains('permissions: {}'), reason: '$job perms');
        // No checkout, no cache, no repo code on the sign runner.
        expect(block, isNot(contains('actions/checkout')), reason: job);
        expect(block, isNot(contains('actions/cache')), reason: job);
        expect(block, isNot(contains('cache: true')), reason: job);
        expect(block, isNot(contains('scripts/')), reason: job);
        expect(block, isNot(contains('flutter ')), reason: job);
        expect(block, isNot(contains('contents: write')), reason: job);
        // Downloads exactly one named unsigned artifact.
        expect(_count(block, 'download-artifact@'), 1, reason: job);
      }
      // Unsigned/signed intermediates are exact-name, retention 1.
      for (final name in unsignedNames[entry.key]!) {
        expect(_count(text, 'name: $name\n'), 2, reason: name);
      }
      expect(
        _count(text, 'retention-days: 1'),
        entry.key == 'release.yml' ? 4 : 2,
        reason: entry.key,
      );
      // Final artifact names unchanged.
      for (final name in finalNames[entry.key]!) {
        expect(text, contains('name: $name\n'), reason: name);
      }
      // Secrets are referenced only inside sign jobs: every
      // secrets.KEYSTORE_BASE64 materialization sits in a sign job
      // (the HAS_RELEASE_KEYSTORE expression in build is the one
      // other reference and materializes nothing).
      final materialized = _count(text, 'KEYSTORE_BASE64: \${{ secrets.');
      expect(materialized, entry.value.length, reason: entry.key);
    }
    // Write only in publish jobs. Integrate23 split the linux
    // attach out of the build job: linux is read-only while it
    // runs repo code, publish-linux holds the write token with
    // no checkout and no repo code.
    final release = _src('.github/workflows/release.yml');
    expect(_job(release, 'build'), isNot(contains('contents: write')));
    expect(_job(release, 'publish'), contains('contents: write'));
    expect(_job(release, 'linux'), isNot(contains('contents: write')));
    expect(_job(release, 'linux'), contains('contents: read'));
    expect(_job(release, 'linux'), contains('needs: [build, sign, publish]'));
    final publishLinux = _job(release, 'publish-linux');
    expect(publishLinux, contains('contents: write'));
    expect(publishLinux, contains('needs: [linux]'));
    expect(publishLinux, isNot(contains('actions/checkout')));
    expect(publishLinux, isNot(contains('scripts/')));
    expect(publishLinux, isNot(contains('flutter ')));
    final releaseApk = _src('.github/workflows/release-apk-rust.yml');
    expect(_job(releaseApk, 'build-apk'), isNot(contains('contents: write')));
    expect(_job(releaseApk, 'publish-apk'), contains('contents: write'));
    final buildApk = _src('.github/workflows/build-apk-rust.yml');
    expect(buildApk, isNot(contains('contents: write')));
    expect(_job(buildApk, 'publish-apk'), contains('contents: read'));
  });

  test('dormant leaves verbatim below header, no callers (79 -> 75)', () {
    const expected = {
      'lib/core/agent_browser/agent_browser_annotate_bridge.dart':
          '5e7321d25c46480ef564941f9647010a09a48abe6e6223acea8a29d559a57104',
      'lib/core/agent_browser/agent_browser_annotate_models.dart':
          'c3fdc3c05bf75805ce41c37c8c4dfcc0498c41a4e8b77e6e9b50d1367560ac1c',
      'lib/core/agent_browser/agent_browser_annotate_script.dart':
          '7beddc8b862014083196a9b52c018043911cc36ebf4c4a17d2def437d971450a',
      'lib/core/services/cloud_machines_service.dart':
          '60b64de734524bcacd8843bc5fdd38de987cc8a40da4f46a44cd36ee264bd269',
    };
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        '// Dormant leaf ported from Ares v5.5.2 (${entry.key}),',
      );
      expect(lines[1], '// no callers wired.');
      expect(lines[2], startsWith('// WIRING GATE: dormant'));
      expect(
        sha256.convert(utf8.encode(lines.skip(5).join('\n'))).toString(),
        entry.value,
        reason: entry.key,
      );
    }
    final basenames = expected.keys.map((p) => p.split('/').last).toSet();
    // Dormant-on-dormant importers, exact path -> exact basenames
    // only; dormant-on-dormant is not wiring. The integrate22
    // dormant annotate strip leaf imports the annotate models
    // verbatim (hash-pinned in integrate22_test, no wired
    // caller). No whole-path skip: an exempt path naming any
    // other leaf still offends.
    const allowedByPath = {
      'lib/nextgen/ui/agent_browser_annotate_strip.dart': {
        'agent_browser_annotate_models.dart',
      },
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (expected.containsKey(entity.path)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      final content = entity.readAsStringSync();
      for (final basename in basenames) {
        if (!allowed.contains(basename) && content.contains(basename)) {
          offenders.add('${entity.path}: $basename');
        }
      }
    }
    expect(offenders, isEmpty);
    // Prerequisites, verbatim params/const from v5.5.2.
    final draft = _src('lib/core/services/attachment_draft_service.dart');
    expect(draft, contains('String? displayName,'));
    expect(
      draft,
      contains('int maxTotalBytes = maxRemoteAttachmentDraftBytes,'),
    );
    expect(draft, contains("displayName: displayName ?? 'preview-\$pin.png',"));
    expect(
      _src('lib/core/services/hermes_sign_in.dart'),
      contains("const cloudAgentTokenProvider = 'hermes-cloud-agent';"),
    );
  });

  test('parse tier7: counts finite, kanban toString, kind, qid', () {
    // Non-finite counts degrade instead of throwing on toInt().
    final meta = KanbanBoardMeta.fromJson({
      'slug': 'b',
      'counts': {'running': double.infinity, 'ready': 2, 'done': double.nan},
    });
    expect(meta.counts, {'ready': 2});
    // Wrong-type identity/text fields degrade, never stringify.
    final card = KanbanTaskCard.fromJson({
      'id': {'x': 1},
      'title': ['T'],
      'status': true,
      'body': 42,
    });
    expect(card.id, '');
    expect(card.title, '');
    expect(card.status, 'todo');
    expect(card.body, '');
    // Finite numeric id keeps its historic string form; overlong
    // String id (>1024) degrades to the default.
    expect(KanbanTaskCard.fromJson({'id': 7}).id, '7');
    expect(KanbanTaskCard.fromJson({'id': 'a' * 1025}).id, '');
    expect(KanbanTaskCard.fromJson({'id': 'a' * 1024}).id, 'a' * 1024);
    final event = KanbanEventRecord.fromJson({
      'task_id': ['t'],
      'kind': 42,
    });
    expect(event.taskId, isNull);
    expect(event.kind, 'event');
    // Non-exact kind variants decline outright (revise): the
    // parser exact-matches, so a normalized accept would render
    // a folder/network grant as a plain command card. Decline
    // even when the grant target (or a command) is present.
    bool p(Map<String, dynamic> params) =>
        ngServerRequestParseable(method: 'approval', id: 'r1', params: params);
    for (final variant in [' Access ', 'ACCESS', 'access ', ' Access']) {
      expect(p({'kind': variant, 'path': '/tmp'}), isFalse, reason: variant);
      expect(p({'kind': variant, 'command': 'ls'}), isFalse, reason: variant);
    }
    for (final variant in ['NETWORK', ' Network ', 'network\t']) {
      expect(
        p({'kind': variant, 'host': 'example.com'}),
        isFalse,
        reason: variant,
      );
      expect(p({'kind': variant, 'command': 'ls'}), isFalse, reason: variant);
    }
    // Exact kinds keep their tier-1 targets; unknown/absent kind
    // keeps the plain-command path.
    expect(p({'kind': 'access', 'path': '/tmp'}), isTrue);
    expect(p({'kind': 'access', 'command': 'ls'}), isFalse);
    expect(p({'kind': 'network', 'host': 'example.com'}), isTrue);
    expect(p({'kind': 'network', 'command': 'ls'}), isFalse);
    expect(p({'kind': 'command', 'command': 'ls'}), isTrue);
    expect(p({'command': 'ls'}), isTrue);
    // Parser level: variants parse to null, exact kinds parse.
    NgInputRequest? parse(Map<String, dynamic> params) => NgInputRequest.parse(
      NgServerRequest(
        GatewayServerRequest.forTesting(
          id: 'r1',
          method: 'approval',
          params: params,
        ),
      ),
    );
    expect(parse({'kind': ' Access ', 'path': '/tmp'}), isNull);
    expect(parse({'kind': 'NETWORK', 'host': 'example.com'}), isNull);
    expect(parse({'kind': 'access', 'path': '/tmp'}), isNotNull);
    expect(parse({'kind': 'network', 'host': 'example.com'}), isNotNull);
    // Qid trim dedupe: 'a' vs ' a ' is one question twice.
    bool clarify(List<Object?> questions) => ngServerRequestParseable(
      method: 'clarify',
      id: 'r1',
      params: {'questions': questions},
    );
    expect(
      clarify([
        {'qid': 'a', 'question': 'One?'},
        {'qid': ' a ', 'question': 'Two?'},
      ]),
      isFalse,
    );
    expect(
      clarify([
        {'qid': 'a', 'question': 'One?'},
        {'qid': 'b', 'question': 'Two?'},
      ]),
      isTrue,
    );
  });

  test('linux gate truth table: sign failure never attaches', () {
    final linux = _job(_src('.github/workflows/release.yml'), 'linux');
    expect(linux, contains('needs: [build, sign, publish]'));
    // Pin the exact gate (whitespace-normalized): the no-keystore
    // path requires sign skipped, so a failed/cancelled sign --
    // which also skips publish -- cannot reach Linux attach.
    final normalized = linux.replaceAll(RegExp(r'\s+'), ' ');
    expect(
      normalized,
      contains(
        "if: >- always() && "
        "(github.event_name != 'workflow_dispatch' || "
        "!inputs.automotive_only) && "
        "(needs.publish.result == 'success' || "
        "(needs.build.result == 'success' && "
        "needs.sign.result == 'skipped' && "
        "needs.publish.result == 'skipped') || "
        "(github.event_name == 'workflow_dispatch' && "
        "inputs.linux_only))",
      ),
    );
    // Truth table for the pinned gate. Columns: dispatch,
    // automotive_only, linux_only, build, sign, publish -> runs.
    bool gate(
      bool dispatch,
      bool automotiveOnly,
      bool linuxOnly,
      String build,
      String sign,
      String publish,
    ) =>
        (!dispatch || !automotiveOnly) &&
        (publish == 'success' ||
            (build == 'success' && sign == 'skipped' && publish == 'skipped') ||
            (dispatch && linuxOnly));
    final rows = <(bool, bool, bool, String, String, String, bool)>[
      // Tag, signed + published: attach after release exists.
      (false, false, false, 'success', 'success', 'success', true),
      // Tag/dispatch, sign failed or cancelled: publish skipped
      // but Linux must NOT run (the revise hole).
      (false, false, false, 'success', 'failure', 'skipped', false),
      (false, false, false, 'success', 'cancelled', 'skipped', false),
      (true, false, false, 'success', 'failure', 'skipped', false),
      // No keystore: sign+publish skipped, build success: runs
      // (debug-validation dispatch; tagged build itself refuses).
      (true, false, false, 'success', 'skipped', 'skipped', true),
      // Publish failed after signing: blocked.
      (false, false, false, 'success', 'success', 'failure', false),
      // Build failed: everything downstream skipped, blocked.
      (false, false, false, 'failure', 'skipped', 'skipped', false),
      // linux_only dispatch: build/sign/publish skipped, runs.
      (true, false, true, 'skipped', 'skipped', 'skipped', true),
      // automotive_only dispatch: never Linux.
      (true, true, false, 'skipped', 'skipped', 'skipped', false),
      (true, true, true, 'skipped', 'skipped', 'skipped', false),
    ];
    for (final (dispatch, auto, linuxOnly, build, sign, publish, runs)
        in rows) {
      expect(
        gate(dispatch, auto, linuxOnly, build, sign, publish),
        runs,
        reason: '$dispatch/$auto/$linuxOnly $build/$sign/$publish',
      );
    }
  });

  test('a11y liveRegion error dialogs + dependabot fleet fixture', () {
    const liveRegions = {
      'lib/core/widgets/connection_editor_dialogs.dart': 3,
      'lib/core/widgets/gateway_approval_dialog.dart': 1,
      'lib/core/widgets/gateway_clarify_dialog.dart': 1,
      'lib/core/widgets/gateway_sensitive_prompt_dialog.dart': 1,
    };
    for (final entry in liveRegions.entries) {
      expect(
        _count(_src(entry.key), 'liveRegion: true'),
        entry.value,
        reason: entry.key,
      );
    }
    final dependabot = _src('.github/dependabot.yml');
    expect(dependabot, contains('directory: "/tool/fleet_ssh_fixture"'));
    expect(_count(dependabot, 'package-ecosystem: "gomod"'), 2);
  });
}
