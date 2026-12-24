// Integrate14 dormant leaves tier-A (Ares v5.5.2 verbatim + header
// gate, no callers wired): managed_server_release,
// model_booster_runner, local_models_client, agent_browser_script.
// Lib missing vs v5.5.2: 100 -> 96. Unit groups pilah from upstream
// desktop_local_runtime_services_test (LocalModelsClient group) and
// agent_browser_script_test (Node group; Url/Rules groups already
// covered in this repo, not duplicated).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_script.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/local_models_client.dart';
import 'package:hermes_android/core/services/managed_server_release.dart';
import 'package:hermes_android/core/services/model_booster_runner.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('leaf bodies are byte-identical to v5.5.2 below the header', () {
    const expected = {
      'lib/core/services/managed_server_release.dart': (
        5,
        '5f2a543f264511ba83219c745636f34392227e1861579928402b97b97c44b43f',
      ),
      'lib/core/services/model_booster_runner.dart': (
        5,
        '16941233893ba74276e64e75f061ebe8ee539960dadb7a0e03911e024c1171f1',
      ),
      'lib/core/services/desktop_local_runtime/local_models_client.dart': (
        5,
        '8f43b2eab7c7a52d138956f498a4e88ff64bac941c7235a9656a4f288699c801',
      ),
      'lib/core/agent_browser/agent_browser_script.dart': (
        5,
        'ccd34af9b1cb1d6a605f780762b0c23730ec7588120af43b88fda68a9209356e',
      ),
    };
    for (final entry in expected.entries) {
      final text = File(entry.key).readAsStringSync();
      final body = text.split('\n').skip(entry.value.$1).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value.$2,
        reason: entry.key,
      );
      expect(
        text.split('\n').first,
        startsWith('// Dormant leaf ported from Ares v5.5.2'),
        reason: entry.key,
      );
      expect(text, contains('WIRING GATE'), reason: entry.key);
      expect(text, contains('no callers wired'), reason: entry.key);
    }
  });

  test('no lib caller imports the new leaves (dormant scan)', () {
    const leaves = {
      'managed_server_release.dart',
      'model_booster_runner.dart',
      'local_models_client.dart',
      'agent_browser_script.dart',
    };
    // Dormant-on-dormant importers, exact path -> exact basenames
    // only (integrate23 tightened the old whole-path skip): the
    // integrate16 dormant installers, the integrate18 dormant
    // managed-server screen, and the integrate23 dormant leaves
    // import these leaves verbatim while staying dormant
    // themselves (hash-pinned in their batch tests, no wired
    // caller). An exempt path naming any other leaf still
    // offends.
    const allowedByPath = {
      'lib/core/services/managed_server_installer.dart': {
        'managed_server_release.dart',
      },
      'lib/core/services/model_booster_installer.dart': {
        'model_booster_runner.dart',
      },
      'lib/core/screens/managed_server_installer_screen.dart': {
        'managed_server_release.dart',
      },
      'lib/core/services/desktop_local_runtime/desktop_local_runtime_platform.dart':
          {'local_models_client.dart'},
      'lib/nextgen/ui/model_booster_install_page.dart': {
        'model_booster_runner.dart',
      },
      'lib/nextgen/ui/desktop_local_runtime_view.dart': {
        'local_models_client.dart',
      },
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (leaves.contains(entity.path.split('/').last)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      // Whole-content scan (same strength as the media validator
      // scan): indented, comment-prefixed, or line-split imports
      // cannot evade a per-line import/export check.
      final content = entity.readAsStringSync();
      for (final leaf in leaves) {
        if (!allowed.contains(leaf) && content.contains(leaf)) {
          offenders.add('${entity.path}: $leaf');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('managed/booster pins are the upstream constants', () {
    expect(managedServerRelease, isNotEmpty);
    expect(managedServerInstallerSha256, hasLength(64));
    expect(managedServerInstallerUrl, startsWith('https://'));
    expect(modelBoosterPluginVersion, isNotEmpty);
    expect(modelBoosterRunnerSha256, hasLength(64));
    expect(modelBoosterBundleSha256, hasLength(64));
    // The embedded runner carries its own bundle pin.
    expect(modelBoosterRunnerPython, contains(modelBoosterBundleSha256));
  });

  group('LocalModelsClient (fixtures matching local_models.py)', () {
    test('parses every GET, POST, and DELETE route with Bearer auth', () async {
      final requests = <http.Request>[];
      final mockClient = MockClient((req) async {
        requests.add(req);
        expect(req.headers['Authorization'], 'Bearer test-session-token');
        final path = req.url.path;
        if (req.method == 'GET' && path == '/api/local-models/status') {
          return http.Response(
            jsonEncode({
              'enabled': true,
              'tag': 'b5000',
              'configured_tag': 'b5000',
              'update_available': false,
              'runtime_installed': true,
              'runtime_backend': 'metal',
              'server_running': true,
              'server_base_url': 'http://127.0.0.1:8080/v1',
              'active_model_id': 'Qwen3-4B-Q4_K_M',
              'loaded_models': {'Qwen3-4B-Q4_K_M': 'loaded'},
              'loading': {
                'Qwen3-4B-Q4_K_M': {'stage': 'weights', 'percent': 100},
              },
              'models': [
                {
                  'id': 'Qwen3-4B-Q4_K_M',
                  'size_bytes': 2600000000,
                  'size_label': '2.4 GB',
                },
              ],
              'models_dir': '/home/models',
            }),
            200,
          );
        }
        if (req.method == 'GET' && path == '/api/local-models/hardware') {
          return http.Response(
            jsonEncode({
              'uma': true,
              'vram_total_bytes': 34359738368,
              'vram_usable_bytes': 25769803776,
              'ram_total_bytes': 34359738368,
              'ram_available_bytes': 19327352832,
              'vram_label': '32.0 GB',
              'gpu_name': 'Apple M3 Max',
              'gpu_util_percent': 12.5,
              'vram_used_bytes': 4294967296,
            }),
            200,
          );
        }
        if (req.method == 'GET' && path == '/api/local-models/catalog') {
          return http.Response(
            jsonEncode({
              'models': [
                {
                  'id': 'qwen3-4b',
                  'display_name': 'Qwen3 4B',
                  'description': 'Fast general model',
                  'native_context': 131072,
                  'native_context_label': '128K',
                  'recommended': true,
                  'recommended_reason': 'Best fit for this GPU',
                  'downloaded': true,
                  'downloaded_model_id': 'Qwen3-4B-Q4_K_M',
                  'downloaded_quant': 'Q4_K_M',
                  'mtp': false,
                  'vision': true,
                  'needs_engine': false,
                  'min_engine': null,
                  'fits': true,
                  'model_id': 'Qwen3-4B-Q4_K_M',
                  'quant': 'Q4_K_M',
                  'quant_validated': true,
                  'size_bytes': 2600000000,
                  'size_label': '2.4 GB',
                  'variant_count': 3,
                  'quant_reason': 'Recommended build (Q4_K_M)',
                  'start_window': 65536,
                  'start_window_label': '64K',
                  'spilled': false,
                  'fit_summary': 'starts at 64K and grows toward 128K',
                },
                {
                  'id': 'qwen3-72b',
                  'display_name': 'Qwen3 72B',
                  'description': 'Flagship model',
                  'native_context': 131072,
                  'native_context_label': '128K',
                  'recommended': false,
                  'downloaded': false,
                  'fits': false,
                  'size_bytes': 48000000000,
                  'size_label': '44.7 GB',
                  'fit_summary': 'Needs more memory than this machine has',
                  'fit_detail': 'even Q3_K_M exceeds GPU + system memory',
                },
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' && path == '/api/local-models/jobs') {
          return http.Response(
            jsonEncode({
              'jobs': [
                {
                  'job_id': 'abc123def456',
                  'kind': 'model-download',
                  'target': 'Qwen3 4B (Q4_K_M)',
                  'model_id': 'qwen3-4b',
                  'status': 'running',
                  'phase': 'downloading',
                  'detail': 'Downloading Qwen3 4B',
                  'total_bytes': 1000,
                  'done_bytes': 500,
                  'started_at': 1700000000.0,
                  'error': null,
                  'pause_requested': false,
                  'can_pause': true,
                  'can_resume': false,
                  'percent': 50,
                  'bytes_per_sec': 10485760.0,
                  'eta_seconds': 12,
                },
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' &&
            path == '/api/local-models/jobs/abc123def456') {
          return http.Response(
            jsonEncode({
              'job_id': 'abc123def456',
              'kind': 'model-download',
              'status': 'paused',
              'can_pause': false,
              'can_resume': true,
              'done_bytes': 500,
              'total_bytes': 1000,
            }),
            200,
          );
        }
        if (req.method == 'GET' && path == '/api/local-models/search') {
          expect(req.url.queryParameters['q'], 'qwen3');
          expect(req.url.queryParameters['limit'], '10');
          return http.Response(
            jsonEncode({
              'hits': [
                {
                  'repo': 'Qwen/Qwen3-0.6B-GGUF',
                  'downloads': 50000,
                  'likes': 420,
                  'updated': '2026-01-01',
                  'gated': false,
                },
              ],
            }),
            200,
          );
        }
        if (req.method == 'GET' && path == '/api/local-models/search/files') {
          expect(req.url.queryParameters['repo'], 'Qwen/Qwen3-0.6B-GGUF');
          return http.Response(
            jsonEncode({
              'files': [
                {
                  'label': 'Q8_0',
                  'paths': ['Qwen3-0.6B-Q8_0.gguf'],
                  'total_bytes': 639446688,
                  'fit': 'fits-gpu',
                },
              ],
            }),
            200,
          );
        }
        if (req.method == 'POST' &&
            path == '/api/local-models/runtime/install') {
          return http.Response(
            jsonEncode({'job_id': 'j-rt', 'backend': 'metal', 'tag': 'b5000'}),
            200,
          );
        }
        if (req.method == 'POST' && path == '/api/local-models/download') {
          return http.Response(
            jsonEncode({'job_id': 'j-dl', 'model_id': 'Qwen3-4B-Q4_K_M'}),
            200,
          );
        }
        if (req.method == 'POST' &&
            path == '/api/local-models/download/pause') {
          return http.Response(jsonEncode({'ok': true, 'paused': true}), 200);
        }
        if (req.method == 'POST' &&
            path == '/api/local-models/download/resume') {
          return http.Response(jsonEncode({'ok': true, 'resumed': true}), 200);
        }
        if (req.method == 'POST' && path == '/api/local-models/quickstart') {
          return http.Response(
            jsonEncode({'job_id': 'j-qs', 'model_id': 'qwen3-4b'}),
            200,
          );
        }
        if (req.method == 'POST' && path == '/api/local-models/server') {
          return http.Response(jsonEncode({'ok': true, 'action': 'stop'}), 200);
        }
        if (req.method == 'POST' && path == '/api/local-models/eject') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (req.method == 'POST' && path == '/api/local-models/activate') {
          return http.Response(jsonEncode({'job_id': 'j-act'}), 200);
        }
        if (req.method == 'POST' &&
            path == '/api/local-models/download-browsed') {
          return http.Response(
            jsonEncode({'job_id': 'j-hf', 'model_id': 'Qwen3-0.6B-Q8_0'}),
            200,
          );
        }
        if (req.method == 'POST' && path == '/api/local-models/sideload') {
          return http.Response(
            jsonEncode({'ok': true, 'model_id': 'custom-model'}),
            200,
          );
        }
        if (req.method == 'DELETE' &&
            path == '/api/local-models/models/Qwen3-4B-Q4_K_M') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response(jsonEncode({'detail': 'Not Found'}), 404);
      });

      final api = LocalModelsClient(
        port: 9119,
        token: 'test-session-token',
        client: mockClient,
      );

      final st = await api.status();
      expect(st.enabled, isTrue);
      expect(st.runtimeBackend, 'metal');
      expect(st.activeModelId, 'Qwen3-4B-Q4_K_M');
      expect(st.loadedModels['Qwen3-4B-Q4_K_M'], 'loaded');
      expect(st.models.single.sizeLabel, '2.4 GB');

      final hw = await api.hardware();
      expect(hw.uma, isTrue);
      expect(hw.gpuName, 'Apple M3 Max');
      expect(hw.vramLabel, '32.0 GB');

      final cat = await api.catalog();
      expect(cat, hasLength(2));
      expect(cat[0].fits, isTrue);
      expect(cat[0].recommended, isTrue);
      expect(cat[0].vision, isTrue);
      expect(cat[1].fits, isFalse);
      expect(cat[1].fitDetail, contains('exceeds'));

      final jobs = await api.jobs();
      expect(jobs.single.fraction, 0.5);
      expect(jobs.single.canPause, isTrue);

      final paused = await api.job('abc123def456');
      expect(paused.isPaused, isTrue);
      expect(paused.canResume, isTrue);

      final hits = await api.search('qwen3', limit: 10);
      expect(hits.single.repo, 'Qwen/Qwen3-0.6B-GGUF');
      final files = await api.searchFiles('Qwen/Qwen3-0.6B-GGUF');
      expect(files.single.fit, 'fits-gpu');

      expect((await api.installRuntime(backend: 'metal')).jobId, 'j-rt');
      expect((await api.download('qwen3-4b')).jobId, 'j-dl');
      expect(await api.pauseDownload('j-dl'), isTrue);
      expect(await api.resumeDownload('j-dl'), isTrue);
      expect((await api.quickstart()).jobId, 'j-qs');
      await api.server(start: false);
      await api.eject('Qwen3-4B-Q4_K_M');
      expect((await api.activate('Qwen3-4B-Q4_K_M')).jobId, 'j-act');
      expect(
        (await api.downloadBrowsed('Qwen/Qwen3-0.6B-GGUF', [
          'Qwen3-0.6B-Q8_0.gguf',
        ])).jobId,
        'j-hf',
      );
      expect(await api.sideload('/tmp/custom-model.gguf'), 'custom-model');
      await api.deleteModel('Qwen3-4B-Q4_K_M');

      expect(requests.length, 18);
    });

    test(
      'maps 404 Not Found to LocalModelsApiException.notAvailable',
      () async {
        final api = LocalModelsClient(
          port: 9119,
          token: 'tok',
          client: MockClient(
            (_) async =>
                http.Response(jsonEncode({'detail': 'Not Found'}), 404),
          ),
        );
        await expectLater(
          api.status(),
          throwsA(
            isA<LocalModelsApiException>().having(
              (e) => e.notAvailable,
              'notAvailable',
              isTrue,
            ),
          ),
        );
      },
    );
  });

  group('AgentBrowserScript executed in Node', () {
    test(
      'runs real ES5 engine for read, elements/delta, secret redaction, actions, stale refs and annotations',
      () async {
        final which = await Process.run('which', ['node']);
        if (which.exitCode != 0) {
          return;
        }

        // Pure JS DOM stub running the exact AgentBrowserScript.engineSource.
        final runner =
            '''
const engine = ${AgentBrowserScript.engineSource};

class FakeEvent {
  constructor(type, init) { this.type = type; Object.assign(this, init || {}); }
}
class FakeEl {
  constructor(tag, attrs = {}, text = '') {
    this.tagName = tag.toUpperCase();
    this.attrs = Object.assign({}, attrs);
    this.id = attrs.id || '';
    this.type = attrs.type || '';
    this.value = attrs.value || '';
    this.textContent = text;
    this.disabled = !!attrs.disabled;
    this.checked = !!attrs.checked;
    this.events = [];
    this.children = [];
    this.style = { props: {}, setProperty(k, v) { this.props[k] = v; } };
    this.connected = true;
    this.clicked = 0;
    this.focused = 0;
    this.form = null;
  }
  getAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null; }
  setAttribute(k, v) { this.attrs[k] = String(v); }
  getBoundingClientRect() { return { left: 10, top: 20, right: 110, bottom: 50, width: 100, height: 30 }; }
  closest() { return null; }
  contains(other) { return other === this; }
  scrollIntoView() {}
  focus() { this.focused++; }
  click() { this.clicked++; }
  dispatchEvent(ev) { this.events.push(ev.type + (ev.key ? ':' + ev.key : '')); }
  appendChild(c) { this.children.push(c); return c; }
  remove() { this.connected = false; }
  attachShadow() { return { children: [], appendChild(c) { this.children.push(c); return c; } }; }
}

const form = { submitted: 0, requestSubmit() { this.submitted++; } };
const btnSignIn = new FakeEl('button', { id: 'go' }, 'Sign in');
const inpEmail = new FakeEl('input', { type: 'email', placeholder: 'Email', id: 'em' });
inpEmail.form = form;
const inpPass = new FakeEl('input', { type: 'password', placeholder: 'Password', value: 'hunter2', id: 'pw' });
const inpOtp = new FakeEl('input', { type: 'text', autocomplete: 'one-time-code', placeholder: 'Code', value: '123456' });
const inpCard = new FakeEl('input', { type: 'text', autocomplete: 'cc-number', placeholder: 'Card', value: '4111' });
const btnHelp1 = new FakeEl('button', {}, 'Help');
const btnHelp2 = new FakeEl('button', {}, 'Help');
const bodyEl = new FakeEl('body', {}, 'Hello world from Ares');
bodyEl.innerText = 'Hello world from Ares';

let liveList = [btnSignIn, inpEmail, inpPass, inpOtp, inpCard, btnHelp1, btnHelp2];
const doc = {
  title: 'Login Page',
  location: { href: 'https://example.com/login' },
  body: bodyEl,
  documentElement: new FakeEl('html'),
  contains(el) { return el === bodyEl || el === this.documentElement || liveList.indexOf(el) !== -1; },
  createElement(t) { return new FakeEl(t); },
  querySelectorAll() { return liveList; },
  querySelector(sel) {
    if (sel === 'body') return bodyEl;
    if (sel === '#go') return btnSignIn;
    return null;
  }
};
const win = {
  innerWidth: 1024,
  innerHeight: 768,
  scrolledBy: 0,
  scrollBy(opts) { this.scrolledBy += opts.top || 0; },
  getComputedStyle() { return { display: 'block', visibility: 'visible', opacity: '1', clip: 'auto', clipPath: 'none' }; },
  Event: FakeEvent,
  InputEvent: FakeEvent,
  MouseEvent: FakeEvent,
  PointerEvent: FakeEvent,
  KeyboardEvent: FakeEvent,
  setTimeout(fn) { return 1; },
  requestAnimationFrame() { return 1; }
};

function call(op, payload) {
  return JSON.parse(engine(doc, win, op, payload));
}

const out = {};
out.read = call('read', { start: 0, count: 11 });
out.elements1 = call('act', { action: 'elements' });
out.elements2 = call('act', { action: 'elements' });
out.click = call('act', { action: 'click', ref: 'btn-sign-in' });
out.clickCount = btnSignIn.clicked;
out.typeEmail = call('act', { action: 'type', ref: 'inp-email', text: 'sam@example.com', submit: true });
out.emailValue = inpEmail.value;
out.formSubmitted = form.submitted;
out.typePass = call('act', { action: 'type', ref: 'inp-password', text: 'secret' });
out.passValueAfter = inpPass.value;
out.typeOtp = call('act', { action: 'type', ref: 'inp-code', text: '999999' });
out.pressBodyRefused = call('act', { action: 'press', selector: 'body', key: 'j' });
out.pressBodyAllowed = call('act', { action: 'press', selector: 'body', key: 'j', allow_shortcut: true });
out.scroll = call('act', { action: 'scroll', amount: 300 });
out.scrolledBy = win.scrolledBy;
out.pin = call('act', { action: 'pin', ref: 'btn-sign-in', text: 'Primary' });
out.unpin = call('act', { action: 'unpin' });
out.hold = call('act', { action: 'hold' });
out.strobe = call('act', { action: 'strobe' });

// Navigate: old ref must now be reported stale!
doc.location.href = 'https://example.com/dashboard';
out.staleAfterNav = call('act', { action: 'click', ref: 'btn-sign-in' });

process.stdout.write(JSON.stringify(out));
''';

        final proc = await Process.run('node', ['-e', runner]);
        expect(proc.exitCode, 0, reason: 'node stderr: ${proc.stderr}');
        final out = jsonDecode(proc.stdout as String) as Map<String, dynamic>;

        // Read result shape & paging
        final read = out['read'] as Map<String, dynamic>;
        expect(read['kind'], 'url');
        expect(read['url'], 'https://example.com/login');
        expect(read['title'], 'Login Page');
        expect(read['text'], 'Hello world');
        expect(read['start'], 0);
        expect(read['end'], 11);
        expect(read['total_chars'], 21);

        // First elements call -> full inventory with deduplicated refs + redacted secrets
        final el1 = out['elements1'] as Map<String, dynamic>;
        expect(el1['success'], isTrue);
        final list = (el1['elements'] as List).cast<Map<String, dynamic>>();
        final byRef = {for (final e in list) e['ref']: e};
        expect(
          byRef.keys,
          containsAll([
            'btn-sign-in',
            'inp-email',
            'inp-password',
            'inp-code',
            'inp-card',
            'btn-help',
            'btn-help-1',
          ]),
        );
        for (final secretRef in ['inp-password', 'inp-code', 'inp-card']) {
          expect(byRef[secretRef]!['secret'], isTrue, reason: secretRef);
          expect(byRef[secretRef]!['value'], isNull, reason: secretRef);
        }

        // Second elements call -> delta with same == 7
        final el2 = out['elements2'] as Map<String, dynamic>;
        expect(el2['elements'], isNull);
        expect((el2['delta'] as Map)['same'], 7);

        // Click & type + submit
        expect((out['click'] as Map)['success'], isTrue);
        expect(out['clickCount'], 1);
        expect((out['typeEmail'] as Map)['success'], isTrue);
        expect(out['emailValue'], 'sam@example.com');
        expect(out['formSubmitted'], 1);

        // Secret field type refusal
        expect((out['typePass'] as Map)['success'], isFalse);
        expect((out['typePass'] as Map)['error'], 'secret_field');
        expect(out['passValueAfter'], 'hunter2');
        expect((out['typeOtp'] as Map)['success'], isFalse);
        expect((out['typeOtp'] as Map)['error'], 'secret_field');

        // Printable key on body refused unless allow_shortcut
        expect((out['pressBodyRefused'] as Map)['success'], isFalse);
        expect((out['pressBodyRefused'] as Map)['error'], 'shortcut_refused');
        expect((out['pressBodyAllowed'] as Map)['success'], isTrue);

        // Scroll, annotations, strobe
        expect((out['scroll'] as Map)['success'], isTrue);
        expect(out['scrolledBy'], 300);
        expect((out['pin'] as Map)['success'], isTrue);
        expect((out['unpin'] as Map)['success'], isTrue);
        expect((out['hold'] as Map)['success'], isTrue);
        expect((out['strobe'] as Map)['success'], isTrue);

        // Stale ref after navigation
        expect((out['staleAfterNav'] as Map)['success'], isFalse);
        expect(
          (out['staleAfterNav'] as Map)['error'].toString(),
          contains('stale'),
        );
      },
    );
  });
}
