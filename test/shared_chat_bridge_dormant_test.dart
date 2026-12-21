// Integrate11 dormant shared chat bridge (Ares v5.5.2 verbatim, no
// callers wired; turns/setup deferred). Fake-call DTO parsing,
// error mapping, attachment chunking/digest, and error strings.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/ws_client.dart' show JsonRpcError;
import 'package:hermes_android/nextgen/data/shared_chat_bridge.dart';
import 'package:hermes_android/nextgen/data/shared_chat_bridge_strings.dart';

Map<String, dynamic> _envelope(Object? value) => {
  'protocol': 1,
  'value': value,
};

Map<String, dynamic> _jobJson({
  String id = 'job-1',
  List<Object?> attachments = const [],
}) => {
  'job_id': id,
  'revision': 2,
  'session_id': 'sess-1',
  'submission_id': 'sub-1',
  'admission_id': 'adm-1',
  'target_profile_id': 'research',
  'phase': 'ready',
  'snapshot_digest': null,
  'change_seq': 9,
  'reason': null,
  'child_session_id': null,
  'child_submission_id': null,
  'child_admission_id': null,
  'terminal_outcome': null,
  'snapshot': null,
  'attachments': attachments,
};

class _Fake {
  _Fake(this.handler, {this.session = 'sess-1'});
  final String session;
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  handler;
  final calls = <(String, Map<String, dynamic>)>[];
  bool owned = true;

  NgSharedChatBridge get bridge => NgSharedChatBridge(
    (method, params) {
      calls.add((method, params));
      return handler(method, params);
    },
    session,
    owns: () => owned,
  );
}

Matcher _fails(NgBridgeFailure kind, [String? reason]) => throwsA(
  isA<NgBridgeException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.reason, 'reason', reason),
);

void main() {
  test('describe parses DTO and sends protocol envelope params', () async {
    final fake = _Fake(
      (method, params) async => _envelope({
        'available': true,
        'enabled': true,
        'targets': ['research'],
        'settings': {
          'enabled': true,
          'targets': ['research'],
        },
        'features': [
          'attributed-public-history',
          'source-media',
          'durable-dispatch',
          'cross-device-links',
        ],
        'limits': {'targets': 8, 'rows': 256},
        'documents': ['doc-1'],
      }),
    );
    final description = await fake.bridge.describe();
    expect(description.supportsShared, isTrue);
    expect(description.targets, ['research']);
    expect(description.limits['rows'], 256);
    expect(fake.calls.single.$1, 'chat.bridge.describe');
    expect(fake.calls.single.$2, {'session_id': 'sess-1', 'protocol': 1});
  });

  test('stage sends consent and parses page jobs', () async {
    final fake = _Fake(
      (method, params) async => _envelope({
        'jobs': [_jobJson()],
        'change_seq': 9,
      }),
    );
    final page = await fake.bridge.stage(
      'sub-1',
      'key-1',
      ['research'],
      consent: const NgBridgeConsent(
        shareHistory: true,
        shareAttachments: true,
        extraModelUsage: true,
      ),
    );
    expect(page.jobs.single.id, 'job-1');
    expect(page.jobs.single.phase, 'ready');
    expect(page.cursor, isNull);
    final params = fake.calls.single.$2;
    expect(params['consent'], {
      'share_history': true,
      'share_attachments': true,
      'extra_model_usage': true,
    });
    expect(params['targets'], [
      {'profile_id': 'research'},
    ]);
  });

  test('DTO rejects unknown keys, bad phase, dup attachments', () {
    expect(
      () => NgBridgeSettings.fromJson({'enabled': true, 'targets': [], 'x': 1}),
      _fails(NgBridgeFailure.invalid),
    );
    expect(
      () => NgBridgeJob.fromJson({..._jobJson(), 'phase': 'exploded'}),
      _fails(NgBridgeFailure.invalid),
    );
    final attachment = {
      'id': 'att-1',
      'name': 'a.txt',
      'mime': 'text/plain',
      'sha256': 'a' * 64,
      'size': 3,
    };
    expect(
      () =>
          NgBridgeJob.fromJson(_jobJson(attachments: [attachment, attachment])),
      _fails(NgBridgeFailure.invalid),
    );
    expect(
      () => NgBridgeAttachment.fromJson({...attachment, 'sha256': 'XYZ'}),
      _fails(NgBridgeFailure.invalid),
    );
  });

  test('error mapping: unsupported, refused+reason, unknown, stale', () async {
    final unsupported = _Fake(
      (m, p) async => throw JsonRpcError(m, 'no method', code: -32601),
    );
    await expectLater(
      unsupported.bridge.describe(),
      _fails(NgBridgeFailure.unsupported),
    );

    final refused = _Fake(
      (m, p) async =>
          throw JsonRpcError(m, 'no', code: -32000, reason: 'quota_full'),
    );
    await expectLater(
      refused.bridge.describe(),
      _fails(NgBridgeFailure.refused, 'quota_full'),
    );

    final badReason = _Fake(
      (m, p) async =>
          throw JsonRpcError(m, 'no', code: -32000, reason: 'not an id!'),
    );
    await expectLater(
      badReason.bridge.describe(),
      _fails(NgBridgeFailure.refused),
    );

    final boom = _Fake((m, p) async => throw StateError('socket died'));
    await expectLater(boom.bridge.describe(), _fails(NgBridgeFailure.unknown));

    final stale = _Fake((m, p) async => _envelope({'enabled': true}));
    stale.owned = false;
    await expectLater(stale.bridge.describe(), _fails(NgBridgeFailure.stale));
    expect(stale.calls, isEmpty, reason: 'stale owner never calls out');

    final wrongProtocol = _Fake(
      (m, p) async => {'protocol': 2, 'value': <String, dynamic>{}},
    );
    await expectLater(
      wrongProtocol.bridge.describe(),
      _fails(NgBridgeFailure.invalid),
    );
  });

  test('attachment chunks reassemble and digest is verified', () async {
    final bytes = utf8.encode('hello bridge');
    final manifest = NgBridgeAttachment.fromJson({
      'id': 'att-1',
      'name': 'a.txt',
      'mime': 'text/plain',
      'sha256': sha256.convert(bytes).toString(),
      'size': bytes.length,
    });
    final fake = _Fake((method, params) async {
      final offset = params['offset'] as int;
      final chunk = bytes.sublist(
        offset,
        offset + 5 > bytes.length ? bytes.length : offset + 5,
      );
      final next = offset + chunk.length;
      return _envelope({
        'attachment_id': 'att-1',
        'offset': offset,
        'total_size': bytes.length,
        'next_offset': next == bytes.length ? null : next,
        'content_base64': base64Encode(chunk),
      });
    });
    expect(await fake.bridge.attachment('job-1', manifest), bytes);
    expect(fake.calls.length, 3, reason: '5-byte chunks over 12 bytes');

    final corrupt = _Fake(
      (method, params) async => _envelope({
        'attachment_id': 'att-1',
        'offset': 0,
        'total_size': bytes.length,
        'next_offset': null,
        'content_base64': base64Encode(utf8.encode('HELLO BRIDGE')),
      }),
    );
    await expectLater(
      corrupt.bridge.attachment('job-1', manifest),
      _fails(NgBridgeFailure.invalid),
    );
  });

  test('incomplete consent refused locally, zero network', () async {
    for (final consent in [
      const NgBridgeConsent(
        shareHistory: false,
        shareAttachments: true,
        extraModelUsage: true,
      ),
      const NgBridgeConsent(
        shareHistory: true,
        shareAttachments: false,
        extraModelUsage: true,
      ),
      const NgBridgeConsent(
        shareHistory: true,
        shareAttachments: true,
        extraModelUsage: false,
      ),
    ]) {
      final fake = _Fake((m, p) async => _envelope({'jobs': []}));
      await expectLater(
        fake.bridge.stage('sub-1', 'key-1', ['research'], consent: consent),
        _fails(NgBridgeFailure.refused, 'consent_incomplete'),
      );
      expect(fake.calls, isEmpty, reason: 'no network without consent');
    }
  });

  test(
    'malformed content_base64 maps to invalid, not FormatException',
    () async {
      final manifest = NgBridgeAttachment.fromJson({
        'id': 'att-1',
        'name': 'a.txt',
        'mime': 'text/plain',
        'sha256': 'a' * 64,
        'size': 3,
      });
      for (final bad in ['!!!not-base64!!!', 'abc', 'a===']) {
        final fake = _Fake(
          (method, params) async => _envelope({
            'attachment_id': 'att-1',
            'offset': 0,
            'total_size': 3,
            'next_offset': null,
            'content_base64': bad,
          }),
        );
        await expectLater(
          fake.bridge.attachment('job-1', manifest),
          _fails(NgBridgeFailure.invalid),
        );
      }
    },
  );

  test('error strings map every failure kind (en defaults)', () {
    expect(
      ngBridgeErrorMessage(
        const NgBridgeException(NgBridgeFailure.unsupported),
      ),
      contains('compatible server update'),
    );
    expect(
      ngBridgeErrorMessage(const NgBridgeException(NgBridgeFailure.invalid)),
      contains('incompatible sharing response'),
    );
    for (final kind in [NgBridgeFailure.stale, NgBridgeFailure.unknown]) {
      expect(
        ngBridgeErrorMessage(NgBridgeException(kind)),
        contains('Sharing confirmation is unavailable'),
      );
    }
    expect(
      ngBridgeErrorMessage(
        const NgBridgeException(NgBridgeFailure.refused, 'quota_full'),
      ),
      contains('refused (quota_full)'),
    );
    expect(
      ngBridgeErrorMessage(const NgBridgeException(NgBridgeFailure.refused)),
      contains('refused (request_refused)'),
    );
  });

  group('integrate13 consent + stage validation (zero network)', () {
    const complete = NgBridgeConsent(
      shareHistory: true,
      shareAttachments: true,
      extraModelUsage: true,
    );
    _Fake okFake() => _Fake(
      (m, p) async => _envelope(
        m.endsWith('settings')
            ? {'enabled': p['enabled'], 'targets': p['targets']}
            : {'jobs': <Object?>[], 'change_seq': 1},
      ),
    );

    test('configure enabled:true without complete consent refused', () async {
      for (final consent in <NgBridgeConsent?>[
        null,
        const NgBridgeConsent(
          shareHistory: false,
          shareAttachments: true,
          extraModelUsage: true,
        ),
        const NgBridgeConsent(
          shareHistory: true,
          shareAttachments: false,
          extraModelUsage: true,
        ),
        const NgBridgeConsent(
          shareHistory: true,
          shareAttachments: true,
          extraModelUsage: false,
        ),
      ]) {
        final fake = okFake();
        await expectLater(
          fake.bridge.configure(['research'], enabled: true, consent: consent),
          _fails(NgBridgeFailure.refused, 'consent_incomplete'),
        );
        expect(fake.calls, isEmpty, reason: 'zero network on refuse');
      }
    });

    test('configure enabled:true with complete consent sends', () async {
      final fake = okFake();
      final settings = await fake.bridge.configure(
        ['research'],
        enabled: true,
        consent: complete,
      );
      expect(settings.enabled, isTrue);
      expect(fake.calls.single.$1, 'chat.bridge.settings');
    });

    test('revoke (enabled:false) needs no consent', () async {
      final fake = okFake();
      final settings = await fake.bridge.configure([], enabled: false);
      expect(settings.enabled, isFalse);
      expect(fake.calls, hasLength(1));
    });

    test('configure validates targets, zero network on refuse', () async {
      final badTargets = <List<String>>[
        [],
        ['research', 'research'],
        [for (var i = 0; i < 9; i++) 't$i'],
        ['bad id!'],
        [''],
        ['x' * 161],
      ];
      for (final targets in badTargets) {
        final fake = okFake();
        await expectLater(
          fake.bridge.configure(targets, enabled: true, consent: complete),
          _fails(NgBridgeFailure.invalid),
          reason: 'configure $targets',
        );
        expect(fake.calls, isEmpty, reason: 'zero network: $targets');
      }
      // Revoke needs no consent and may clear targets, but a
      // malformed target list is still refused locally.
      for (final targets in <List<String>>[
        ['research', 'research'],
        [for (var i = 0; i < 9; i++) 't$i'],
        ['bad id!'],
      ]) {
        final fake = okFake();
        await expectLater(
          fake.bridge.configure(targets, enabled: false),
          _fails(NgBridgeFailure.invalid),
          reason: 'revoke $targets',
        );
        expect(fake.calls, isEmpty, reason: 'zero network revoke: $targets');
      }
      final fake = okFake();
      await fake.bridge.configure(
        [for (var i = 0; i < 8; i++) 't$i'],
        enabled: true,
        consent: complete,
      );
      expect(fake.calls, hasLength(1), reason: '8 targets accepted');
    });

    test('configure validates session id, zero network', () async {
      for (final session in ['bad session!', '']) {
        for (final enabled in [true, false]) {
          final fake = _Fake(
            (m, p) async => _envelope({'enabled': enabled, 'targets': []}),
            session: session,
          );
          await expectLater(
            fake.bridge.configure(
              enabled ? ['research'] : [],
              enabled: enabled,
              consent: enabled ? complete : null,
            ),
            _fails(NgBridgeFailure.invalid),
            reason: 'session=$session enabled=$enabled',
          );
          expect(fake.calls, isEmpty, reason: 'zero network: $session');
        }
      }
    });

    test('stage validates targets 1-8 unique id grammar', () async {
      final badTargets = <List<String>>[
        [],
        [for (var i = 0; i < 9; i++) 't$i'],
        ['research', 'research'],
        ['bad id!'],
        [''],
        ['x' * 161],
      ];
      for (final targets in badTargets) {
        final fake = okFake();
        await expectLater(
          fake.bridge.stage('sub-1', 'key-1', targets, consent: complete),
          _fails(NgBridgeFailure.invalid),
          reason: '$targets',
        );
        expect(fake.calls, isEmpty, reason: 'zero network: $targets');
      }
      final fake = okFake();
      await fake.bridge.stage('sub-1', 'key-1', [
        for (var i = 0; i < 8; i++) 't$i',
      ], consent: complete);
      expect(fake.calls, hasLength(1), reason: '8 targets accepted');
    });

    test('stage validates submission/stageKey/session ids', () async {
      for (final (sub, key, session) in [
        ('bad id!', 'key-1', 'sess-1'),
        ('', 'key-1', 'sess-1'),
        ('sub-1', 'bad/key', 'sess-1'),
        ('sub-1', '', 'sess-1'),
        ('sub-1', 'key-1', 'bad session!'),
        ('sub-1', 'key-1', ''),
      ]) {
        final fake = _Fake(
          (m, p) async => _envelope({'jobs': <Object?>[], 'change_seq': 1}),
          session: session,
        );
        await expectLater(
          fake.bridge.stage(sub, key, ['research'], consent: complete),
          _fails(NgBridgeFailure.invalid),
          reason: '$sub/$key/$session',
        );
        expect(fake.calls, isEmpty);
      }
    });
  });
}
