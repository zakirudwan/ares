// Smoke coverage for the dormant Ares v5.3.4 leaf modules ported without
// callers yet (agent_browser_url, agent_mentions, markdown_runs). Upstream
// has no standalone tests for these files; this pins their basic contracts
// until the Discover/rooms/Agents batches wire them up.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_url.dart';
import 'package:hermes_android/core/composer/agent_mentions.dart';
import 'package:hermes_android/nextgen/ui/markdown_runs.dart';

void main() {
  test('agent browser url normalises bare hosts and rejects files', () {
    expect(AgentBrowserUrl.normalize('example.com/x'), 'https://example.com/x');
    expect(AgentBrowserUrl.normalize('localhost:9119'), 'http://localhost:9119');
    expect(AgentBrowserUrl.validate('https://example.com').error, isNull);
    expect(AgentBrowserUrl.validate('/etc/passwd').uri, isNull);
    expect(AgentBrowserUrl.validate('').uri, isNull);
  });

  test('agent mentions tokenise outside code and skip emails', () {
    final tokens = agentMentionTokens('hi @hermes and `@skip` mail a@b.co')
        .map((t) => t.handle)
        .toList();
    expect(tokens, ['hermes']);
    expect(publicAgentMentionText('plain'), 'plain');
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
}
