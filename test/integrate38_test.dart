// Integrate38: translate the task_* strings into Spanish (all 46, no
// exempt) and pin both the ARB and generated values.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

const _spanish = <String, String>{
  'task_timeline': 'Cronología de la tarea',
  'task_refresh_history': 'Actualizar historial de la tarea',
  'task_live_preview': 'Vista previa en vivo de eventos de la tarea principal',
  'task_preview_explanation':
      'Solo la vista previa expuesta más reciente; no es una fila de transcripción registrada.',
  'task_preview': 'Vista previa',
  'task_recorded_history': 'Historial registrado de la tarea',
  'task_loading_history': 'Cargando historial de la tarea…',
  'task_empty_history':
      'Aún no hay mensajes registrados. Es posible que la tarea no haya volcado su historial; esto no significa que no haya producido trabajo.',
  'task_load_older': 'Cargar anteriores',
  'task_default_goal': 'Tarea delegada',
  'task_status': 'Estado: {status}',
  'task_identity': 'Tarea: {id}',
  'task_stored_session': 'Sesión almacenada: {id}',
  'task_delegation': 'Delegación: {id}',
  'task_read_only_notice':
      'Solo lectura · el historial registrado puede aparecer después de que la tarea lo vuelque. Actualiza para comprobarlo de nuevo.',
  'task_row_label': '{role} · fila {id}',
  'task_role_assistant': 'Asistente',
  'task_role_user': 'Usuario',
  'task_role_tool': 'Herramienta',
  'task_tool_call': 'Llamada a herramienta · {name}',
  'task_tool_result': 'Resultado de herramienta · {name}',
  'task_call_details': 'ID de llamada: {id}\nArgumentos\n{arguments}',
  'task_result_details': 'ID de llamada: {id}\nResultado\n{result}',
  'task_not_supplied': 'No proporcionado',
  'task_missing_arguments': 'El servidor no conservó los argumentos.',
  'task_image_placeholder': '[imagen]',
  'task_invalid_reference':
      'Transcripción de la tarea no disponible: referencia de sesión almacenada no válida.',
  'task_auth_required':
      'Transcripción de la tarea no disponible: configura la autenticación del Dashboard para esta gateway. La clave del servidor API no puede leer el razonamiento de la tarea.',
  'task_auth_rejected':
      'Transcripción de la tarea no disponible: la autenticación del Dashboard fue rechazada. Comprueba los ajustes del Dashboard de esta gateway.',
  'task_incompatible_history':
      'Transcripción de la tarea no disponible: este Dashboard no proporciona un historial sin procesar acotado compatible para el perfil seleccionado.',
  'task_identity_unproven':
      'Transcripción de la tarea no disponible: el Dashboard no pudo probar la sesión almacenada exacta ni su linaje de compresión. No se muestra ninguna transcripción de otra sesión.',
  'task_partial_compression':
      'Historial parcial: esta tarea continuó tras la compresión, pero esta gateway no ha expuesto una referencia más reciente verificable. Puede faltar la respuesta final. La actualización automática está pausada; usa Actualizar para reintentar.',
  'task_partial_ancestors':
      'Historial parcial: esta gateway omite los ancestros de compresión de esta tarea. Pueden faltar segmentos anteriores de la tarea. Las filas conocidas se conservan; usa Actualizar para reintentar.',
  'task_missing_reference':
      'Transcripción de la tarea no disponible: este servidor no conservó su referencia de sesión.',
  'task_missing_row_identity':
      'Transcripción de la tarea no disponible: este servidor no proporcionó identidades duraderas de filas de mensajes.',
  'task_history_not_ready':
      'El historial de la tarea aún no está disponible (HTTP 404). Es posible que la tarea no lo haya volcado, o que este Dashboard no admita el historial de tareas. Vuelve a intentarlo para comprobarlo.',
  'task_refresh_failed':
      'No se pudo actualizar el historial de la tarea. Comprueba la conexión y vuelve a intentarlo.',
  'task_status_interrupted': 'Interrumpida',
  'task_status_cancelled': 'Cancelada',
  'task_status_requested': 'Solicitada',
  'task_status_thinking': 'Pensando',
  'task_status_tool': 'Usando una herramienta',
  'task_status_pending': 'Pendiente',
  'task_status_dispatched': 'Enviada',
  'task_status_unknown': 'Estado desconocido: {status}',
  'task_tasks_finished': '{count} tarea(s) delegada(s) finalizada(s)',
};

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
  test('task_* es: 46 exact translations, no exempt', () {
    final en = _arb('en');
    final es = _arb('es');
    final enKeys = [
      for (final key in en.keys)
        if (key.startsWith('task_')) key,
    ];
    final esKeys = [
      for (final key in es.keys)
        if (key.startsWith('task_')) key,
    ];
    expect(enKeys, hasLength(46));
    expect(esKeys, enKeys);
    expect(es['task_status'], 'Estado: {status}');
    expect(es['task_delegation'], 'Delegación: {id}');
    expect(_spanish, hasLength(46));

    final placeholder = RegExp(
      r'\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*'
      r'(?:\}|\s*,\s*(?:plural|select|number|date|time)\b)',
    );
    final icu = RegExp(
      r'\{\s*[A-Za-z_][A-Za-z0-9_]*\s*,\s*'
      r'(?:plural|select|number|date|time)\b',
    );
    var differing = 0;
    for (final entry in _spanish.entries) {
      final value = es[entry.key];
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
    expect(differing, 46);
  });

  test('task_* es: generated getters match exact Spanish translations', () {
    final l = lookupAppLocalizations(const Locale('es'));
    for (final entry in _spanish.entries) {
      expect(
        _generated(l, entry.key),
        _render(entry.value),
        reason: '${entry.key} generated',
      );
    }
  });
}
