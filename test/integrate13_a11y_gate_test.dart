// Integrate13 a11y wiring-gate headers for the dormant sidebar /
// markdown leaves. Only the header slice (leading comment block)
// is pinned clause by clause; the body below it must stay
// byte-identical to c4b60be2 (hashes pinned), so a gate edit can
// never smuggle a behaviour change into a dormant leaf.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

(String, String) _split(String path) {
  final text = File(path).readAsStringSync();
  final lines = text.split('\n');
  final firstCode = lines.indexWhere((line) => !line.startsWith('//'));
  return (
    lines.sublist(0, firstCode).join('\n'),
    lines.sublist(firstCode).join('\n'),
  );
}

void main() {
  test('sidebar gate: per-destination, stored, isEnabled clauses', () {
    final (header, body) = _split('lib/nextgen/ui/sidebar_shortcuts_ui.dart');
    expect(
      sha256.convert(utf8.encode(body)).toString(),
      '0dba5067a93a77edb6ec2b55642252ff7dc579e97a2720d4d2294c5656c5a33b',
      reason: 'body byte-identical to c4b60be2',
    );
    for (final clause in [
      'scheduled/insights/capabilities/archived: page pushed',
      'agents/discover: opened via _openAgents/_openDiscover',
      'kanban/projects/memory/skills/models: PARKED',
      'Semantics(enabled: false) / ListTile(enabled: false)',
      'isEnabled false in the semantics tree',
      'Stored state counts, not just the picker',
      'normaliseSidebarShortcuts',
      'must\n// not be silently swapped',
      'announced as Agents, never labelled Discover',
      'selected semantics required',
    ]) {
      expect(header, contains(clause), reason: clause);
    }
  });

  test('markdown gate: mention, link label/non-openable, heading', () {
    final (header, body) = _split('lib/nextgen/ui/markdown_prose.dart');
    expect(
      sha256.convert(utf8.encode(body)).toString(),
      '826c60693b283301e7708805a4d4301b79c0caa1d05901fd35df3059420fe7e7',
      reason: 'body byte-identical to c4b60be2',
    );
    for (final clause in [
      'interactive only when BOTH isAgentMention and',
      'render plain text',
      "Semantics(button: true, label: '@handle, agent'",
      'A non-interactive mention is plain',
      'label algorithm, in order',
      'Link text and\n//     title are never discarded',
      'Non-openable hrefs render as plain',
      'any scheme other than',
      'http/https with an empty host or',
      'mailto/tel with an authority part or an',
      'relative hrefs',
      'flutter_markdown 0.7.7+1 (pubspec.lock) emits NO',
      'no Semantics(header: true) /',
      'h4/h5/h6 fall',
      'bodyLarge 15sp, identical to each other',
    ]) {
      expect(header, contains(clause), reason: clause);
    }
  });
}
