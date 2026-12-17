// Smoke coverage for the dormant Ares v5.3.4 leaf modules ported without
// callers yet (agent_browser_url, agent_mentions, inline_refs,
// session_timeline, agent_browser_rules, project_json_helpers);
// markdown_runs is wired into chat_view. Upstream
// has no standalone tests for these files; this pins their basic contracts
// until the Discover/rooms/Agents batches wire them up.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_url.dart';
import 'package:hermes_android/core/composer/agent_mentions.dart';
import 'package:hermes_android/nextgen/ui/markdown_runs.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_rules.dart';
import 'package:hermes_android/core/composer/inline_refs.dart';
import 'package:hermes_android/core/models/project_json_helpers.dart';
import 'package:hermes_android/core/models/session_timeline.dart';

void main() {
  test('agent browser url normalises bare hosts and rejects files', () {
    expect(AgentBrowserUrl.normalize('example.com/x'), 'https://example.com/x');
    expect(
      AgentBrowserUrl.normalize('localhost:9119'),
      'http://localhost:9119',
    );
    expect(AgentBrowserUrl.validate('https://example.com').error, isNull);
    expect(AgentBrowserUrl.validate('/etc/passwd').uri, isNull);
    expect(AgentBrowserUrl.validate('').uri, isNull);
  });

  test('agent mentions tokenise outside code and skip emails', () {
    final tokens = agentMentionTokens(
      'hi @hermes and `@skip` mail a@b.co',
    ).map((t) => t.handle).toList();
    expect(tokens, ['hermes']);
    expect(publicAgentMentionText('plain'), 'plain');
  });

  test('mention picker filter is insert-only and ambiguity-safe', () {
    expect(filterMentionNames(['zaki', 'zeta', 'bad name'], 'ze'), ['zeta']);
    expect(filterMentionNames(['zaki'], 'file:'), isEmpty);
    expect(filterMentionNames(['zaki'], 'a/b'), isEmpty);
    expect(filterMentionNames(['Zaki', 'zaki'], 'za'), isEmpty);
    expect(formatSuggestionInsertForInlineChip('@zaki'), '@zaki ');
  });

  test('markdown runs split fenced code from text', () {
    final runs = ngSplitCodeFences('before\n```dart\ncode\n```\nafter');
    expect(runs.length, 3);
    expect(runs[0].$2, isFalse);
    expect(runs[1].$2, isTrue);
    expect(runs[2].$2, isFalse);
    final parts = ngCodeFenceParts(runs[1].$1);
    expect(parts.language, 'dart');
    expect(parts.code, contains('code'));
    expect(ngSplitCodeFences(''), isEmpty);
    expect(ngSplitCodeFences('plain'), [('plain', false)]);
  });

  test('inline refs serialise and parse wire kinds', () {
    expect(
      serializeInlineRef(InlineRefKind.file, 'lib/main.dart'),
      '@file:`lib/main.dart`',
    );
    final spans = parseInlineRefs(
      'see @file:`a b.dart` and @url:https://x.co.',
    );
    expect(spans.map((e) => e.kind), [InlineRefKind.file, InlineRefKind.url]);
    expect(spans.first.value, 'a b.dart');
    expect(spans.last.value, 'https://x.co');
    expect(parseInlineRefs('plain @hermes'), isEmpty);
    expect(InlineRefKind.tryParse('nope'), isNull);
  });

  test('session timeline pages parse pagination defensively', () {
    final page = SessionTimelinePage.fromJson({
      'session_id': 's1',
      'entries': [
        {'row_id': 7, 'preview': 'hi', 'timestamp': 1.5},
        'junk',
      ],
      'pagination': {'has_more': true, 'next_cursor': 7, 'total': 9},
    });
    expect(page.entries.single.rowId, 7);
    expect(page.hasMore, isTrue);
    expect(page.nextCursor, 7);
    expect(page.limit, ngTimelinePageLimit);
    expect(formatTruncatedBytes(512), '512 B');
    expect(formatTruncatedBytes(null), isNull);
  });

  test('agent browser rules classify secret fields and stems', () {
    expect(AgentBrowserRules.isSecretField(type: 'password'), isTrue);
    expect(
      AgentBrowserRules.isSecretField(autocomplete: 'section-a cc-number'),
      isTrue,
    );
    expect(AgentBrowserRules.isSecretField(type: 'text'), isFalse);
    expect(AgentBrowserRules.stemOf('button'), 'btn');
    expect(AgentBrowserRules.maxReadChars, 24000);
  });

  test('project json helpers coerce and skip blank session ids', () {
    expect(jsonTrimmedString('  x '), 'x');
    expect(jsonTrimmedString('   '), isNull);
    expect(jsonInt(2.9), 2);
    expect(jsonDouble(2), 2.0);
    final sessions = parseProjectSessions([
      {'id': 'a', 'title': 'A'},
      {'id': '  '},
      'junk',
    ]);
    expect(sessions.map((e) => e.id), ['a']);
    expect(parseProjectSessions('nope'), isEmpty);
  });
}
