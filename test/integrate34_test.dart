// Integrate34: translate the task_* strings into German (task_status stays
// exempt as the English template) and pin both the ARB and generated values.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

const _german = <String, String>{
  'task_timeline': 'Aufgaben-Zeitleiste',
  'task_refresh_history': 'Aufgabenverlauf aktualisieren',
  'task_live_preview': 'Live-Vorschau aus übergeordneten Ereignissen',
  'task_preview_explanation':
      'Nur die zuletzt bereitgestellte Vorschau; '
      'keine aufgezeichnete Transkriptzeile.',
  'task_preview': 'Vorschau',
  'task_recorded_history': 'Aufgezeichneter Aufgabenverlauf',
  'task_loading_history': 'Aufgabenverlauf wird geladen…',
  'task_empty_history':
      'Noch keine aufgezeichneten Nachrichten. Die Aufgabe hat ihren Verlauf '
      'möglicherweise noch nicht geschrieben; das bedeutet nicht, dass keine '
      'Arbeit geleistet wurde.',
  'task_load_older': 'Ältere laden',
  'task_default_goal': 'Delegierte Aufgabe',
  'task_identity': 'Aufgabe: {id}',
  'task_stored_session': 'Gespeicherte Sitzung: {id}',
  'task_delegation': 'Delegierung: {id}',
  'task_read_only_notice':
      'Nur Lesen · der aufgezeichnete Verlauf kann erscheinen, nachdem die '
      'Aufgabe ihren Stand geschrieben hat. Aktualisiere, um erneut zu prüfen.',
  'task_row_label': '{role} · Zeile {id}',
  'task_role_assistant': 'Assistent',
  'task_role_user': 'Benutzer',
  'task_role_tool': 'Werkzeug',
  'task_tool_call': 'Werkzeugaufruf · {name}',
  'task_tool_result': 'Werkzeugergebnis · {name}',
  'task_call_details': 'Aufruf-ID: {id}\nArgumente\n{arguments}',
  'task_result_details': 'Aufruf-ID: {id}\nErgebnis\n{result}',
  'task_not_supplied': 'Nicht angegeben',
  'task_missing_arguments': 'Argumente wurden vom Server nicht aufbewahrt.',
  'task_image_placeholder': '[Bild]',
  'task_invalid_reference':
      'Aufgabenprotokoll nicht verfügbar: ungültige gespeicherte '
      'Sitzungsreferenz.',
  'task_auth_required':
      'Aufgabenprotokoll nicht verfügbar: Dashboard-Anmeldung für dieses '
      'Gateway konfigurieren. Der API-Server-Schlüssel kann den Gedankengang '
      'der Aufgabe nicht lesen.',
  'task_auth_rejected':
      'Aufgabenprotokoll nicht verfügbar: Die Dashboard-Anmeldung wurde '
      'abgelehnt. Prüfe die Dashboard-Einstellungen dieses Gateways.',
  'task_incompatible_history':
      'Aufgabenprotokoll nicht verfügbar: Dieses Dashboard stellt für das '
      'ausgewählte Profil keinen kompatiblen begrenzten Rohverlauf bereit.',
  'task_identity_unproven':
      'Aufgabenprotokoll nicht verfügbar: Das Dashboard konnte die genaue '
      'gespeicherte Sitzung oder ihre Komprimierungsabfolge nicht nachweisen. '
      'Es wird kein Protokoll einer anderen Sitzung angezeigt.',
  'task_partial_compression':
      'Unvollständiger Verlauf: Diese Aufgabe wurde nach einer Komprimierung '
      'fortgesetzt, aber dieses Gateway hat keine überprüfbare neuere Referenz '
      'bereitgestellt. Die endgültige Antwort könnte fehlen. Die automatische '
      'Aktualisierung ist pausiert; verwende „Aktualisieren“, um es erneut zu '
      'versuchen.',
  'task_partial_ancestors':
      'Unvollständiger Verlauf: Dieses Gateway lässt die '
      'Komprimierungsvorfahren dieser Aufgabe weg. Frühere Aufgabenabschnitte '
      'könnten fehlen. Bekannte Zeilen werden beibehalten; verwende '
      '„Aktualisieren“, um es erneut zu versuchen.',
  'task_missing_reference':
      'Aufgabenprotokoll nicht verfügbar: Dieser Server hat die '
      'Sitzungsreferenz nicht aufbewahrt.',
  'task_missing_row_identity':
      'Aufgabenprotokoll nicht verfügbar: Dieser Server hat keine dauerhaften '
      'Identitäten für Nachrichtenzeilen bereitgestellt.',
  'task_history_not_ready':
      'Der Aufgabenverlauf ist noch nicht verfügbar (HTTP 404). Die Aufgabe '
      'hat möglicherweise noch nicht ihren Stand geschrieben, oder dieses '
      'Dashboard unterstützt keinen Aufgabenverlauf. Erneut versuchen, um es '
      'noch einmal zu prüfen.',
  'task_refresh_failed':
      'Der Aufgabenverlauf konnte nicht aktualisiert werden. Prüfe die '
      'Verbindung und versuche es erneut.',
  'task_status_interrupted': 'Unterbrochen',
  'task_status_cancelled': 'Abgebrochen',
  'task_status_requested': 'Angefordert',
  'task_status_thinking': 'Denkt nach',
  'task_status_tool': 'Werkzeug wird verwendet',
  'task_status_pending': 'Ausstehend',
  'task_status_dispatched': 'Versendet',
  'task_status_unknown': 'Unbekannter Status: {status}',
  'task_tasks_finished': '{count} delegierte Aufgabe(n) abgeschlossen',
};

const _exempt = 'Status: {status}';

Map<String, dynamic> _arb(String tag) =>
    jsonDecode(File('lib/l10n/app_$tag.arb').readAsStringSync())
        as Map<String, dynamic>;

String _render(String value) => value
    .replaceAll('{id}', 'ID')
    .replaceAll('{role}', 'ROLE')
    .replaceAll('{name}', 'NAME')
    .replaceAll('{arguments}', 'ARGS')
    .replaceAll('{result}', 'RESULT')
    .replaceAll('{status}', 'STATUS')
    .replaceAll('{count}', 'COUNT');

String _generated(AppLocalizations l, String key) => switch (key) {
  'task_timeline' => l.task_timeline,
  'task_refresh_history' => l.task_refresh_history,
  'task_live_preview' => l.task_live_preview,
  'task_preview_explanation' => l.task_preview_explanation,
  'task_preview' => l.task_preview,
  'task_recorded_history' => l.task_recorded_history,
  'task_loading_history' => l.task_loading_history,
  'task_empty_history' => l.task_empty_history,
  'task_load_older' => l.task_load_older,
  'task_default_goal' => l.task_default_goal,
  'task_status' => l.task_status('STATUS'),
  'task_identity' => l.task_identity('ID'),
  'task_stored_session' => l.task_stored_session('ID'),
  'task_delegation' => l.task_delegation('ID'),
  'task_read_only_notice' => l.task_read_only_notice,
  'task_row_label' => l.task_row_label('ID', 'ROLE'),
  'task_role_assistant' => l.task_role_assistant,
  'task_role_user' => l.task_role_user,
  'task_role_tool' => l.task_role_tool,
  'task_tool_call' => l.task_tool_call('NAME'),
  'task_tool_result' => l.task_tool_result('NAME'),
  'task_call_details' => l.task_call_details('ARGS', 'ID'),
  'task_result_details' => l.task_result_details('ID', 'RESULT'),
  'task_not_supplied' => l.task_not_supplied,
  'task_missing_arguments' => l.task_missing_arguments,
  'task_image_placeholder' => l.task_image_placeholder,
  'task_invalid_reference' => l.task_invalid_reference,
  'task_auth_required' => l.task_auth_required,
  'task_auth_rejected' => l.task_auth_rejected,
  'task_incompatible_history' => l.task_incompatible_history,
  'task_identity_unproven' => l.task_identity_unproven,
  'task_partial_compression' => l.task_partial_compression,
  'task_partial_ancestors' => l.task_partial_ancestors,
  'task_missing_reference' => l.task_missing_reference,
  'task_missing_row_identity' => l.task_missing_row_identity,
  'task_history_not_ready' => l.task_history_not_ready,
  'task_refresh_failed' => l.task_refresh_failed,
  'task_status_interrupted' => l.task_status_interrupted,
  'task_status_cancelled' => l.task_status_cancelled,
  'task_status_requested' => l.task_status_requested,
  'task_status_thinking' => l.task_status_thinking,
  'task_status_tool' => l.task_status_tool,
  'task_status_pending' => l.task_status_pending,
  'task_status_dispatched' => l.task_status_dispatched,
  'task_status_unknown' => l.task_status_unknown('STATUS'),
  'task_tasks_finished' => l.task_tasks_finished('COUNT'),
  _ => throw ArgumentError(key),
};

void main() {
  test('task_* de: 45 exact translations and task_status exempt', () {
    final en = _arb('en');
    final de = _arb('de');
    final enKeys = [
      for (final key in en.keys)
        if (key.startsWith('task_')) key,
    ];
    final deKeys = [
      for (final key in de.keys)
        if (key.startsWith('task_')) key,
    ];
    expect(enKeys, hasLength(46));
    expect(deKeys, enKeys);
    expect(de['task_status'], _exempt);
    expect(de['task_delegation'], 'Delegierung: {id}');
    expect(_german, hasLength(45));

    final placeholder = RegExp(
      r'\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*'
      r'(?:\}|\s*,\s*(?:plural|select|number|date|time)\b)',
    );
    final icu = RegExp(
      r'\{\s*[A-Za-z_][A-Za-z0-9_]*\s*,\s*'
      r'(?:plural|select|number|date|time)\b',
    );
    var differing = 0;
    for (final entry in _german.entries) {
      final value = de[entry.key];
      expect(value, isA<String>(), reason: entry.key);
      expect(value, entry.value, reason: entry.key);
      expect(value, isNot(en[entry.key]), reason: '${entry.key} english');
      expect(
        placeholder.allMatches(value as String).map((m) => m.group(1)).toSet(),
        placeholder
            .allMatches(en[entry.key] as String)
            .map((m) => m.group(1))
            .toSet(),
        reason: '${entry.key} placeholders',
      );
      expect(icu.hasMatch(value), isFalse, reason: '${entry.key} new ICU');
      differing++;
    }
    expect(differing, 45);
  });

  test('task_* de: generated getters match exact German translations', () {
    final l = lookupAppLocalizations(const Locale('de'));
    expect(_generated(l, 'task_status'), _render(_exempt));
    for (final entry in _german.entries) {
      expect(
        _generated(l, entry.key),
        _render(entry.value),
        reason: '${entry.key} generated',
      );
    }
  });
}
