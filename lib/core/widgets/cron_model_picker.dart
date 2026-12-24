import 'dart:convert';

import 'package:flutter/material.dart';

import '../../src/rust/api/cron_model_picker.dart' as rust_cmp;
import '../l10n/l10n.dart';
import '../services/connection_manager.dart';

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
final class _CmpPlanError extends StateError {
  _CmpPlanError(super.message);
}

int _cmpCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _CmpPlanError('_cmpCode plan failed: $e');
  }
  if (code < 0) throw _CmpPlanError('_cmpCode plan decline: $code');
  return code;
}

int _cmpStateCode(ConnectionState state) => switch (state) {
  ConnectionState.none => 0,
  ConnectionState.waiting => 1,
  ConnectionState.active => 2,
  ConnectionState.done => 3,
};

/// A per-job pin, never a mutation of the profile's model configuration.
/// Keep the original route even when it is absent from discovery (custom routes,
/// retired models, or a temporarily unavailable provider).
class CronModelPicker extends StatefulWidget {
  const CronModelPicker({
    required this.client,
    required this.model,
    required this.provider,
    required this.baseUrl,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final DashboardClient client;
  final String model;
  final String provider;
  final String baseUrl;
  final bool enabled;
  final void Function(String model, String provider) onChanged;

  @override
  State<CronModelPicker> createState() => _CronModelPickerState();
}

class _CronModelPickerState extends State<CronModelPicker> {
  late Future<Map<String, dynamic>> _options;

  @override
  void initState() {
    super.initState();
    _options = widget.client.getModelOptions();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _options,
    builder: (context, snapshot) {
      final selected = jsonEncode([
        widget.provider,
        widget.model,
        widget.baseUrl,
      ]);
      final defaultValue = jsonEncode(['', '', '']);
      final choices = <String, String>{
        defaultValue: context.l10n.cron_model_default,
      };
      final providers = snapshot.data?['providers'];
      if (_cmpCode(
            () => rust_cmp
                .cmpProvidersCode(providersIsList: providers is List)
                .toInt(),
          ) ==
          1) {
        for (final provider in (providers! as List).whereType<Map>()) {
          final slug =
              _cmpCode(
                    () => rust_cmp
                        .cmpSlugSourceCode(
                          hasSlugNonnull: provider['slug'] != null,
                        )
                        .toInt(),
                  ) ==
                  0
              ? provider['slug']
              : provider['id'];
          final models = provider['models'];
          if (_cmpCode(
                () => rust_cmp
                    .cmpProviderRowCode(
                      slugIsString: slug is String,
                      slugEmpty: slug is String && slug.isEmpty,
                      modelsIsList: models is List,
                    )
                    .toInt(),
              ) ==
              0) {
            continue;
          }
          for (final entry in models! as List) {
            final entryCode = _cmpCode(
              () => rust_cmp
                  .cmpModelEntryCode(
                    entryIsString: entry is String,
                    entryIsMap: entry is Map,
                  )
                  .toInt(),
            );
            final model = entryCode == 0
                ? entry
                : (entryCode == 1 ? (entry as Map)['id'] : null);
            if (_cmpCode(
                  () => rust_cmp
                      .cmpModelRowCode(
                        modelIsString: model is String,
                        modelEmpty: model is String && model.isEmpty,
                      )
                      .toInt(),
                ) ==
                0) {
              continue;
            }
            choices[jsonEncode([slug, model, ''])] = '$model · $slug';
          }
        }
      }
      // Endpoint-only pins are not default, and a discovered pair without an
      // endpoint is a distinct choice from the same pair with a custom URL.
      final labelCode = _cmpCode(
        () => rust_cmp
            .cmpSelectedLabelCode(
              modelEmpty: widget.model.isEmpty,
              providerEmpty: widget.provider.isEmpty,
              baseUrlEmpty: widget.baseUrl.isEmpty,
            )
            .toInt(),
      );
      choices.putIfAbsent(
        selected,
        () => [
          if (labelCode & 1 != 0) '${widget.model} · ${widget.provider}',
          if (labelCode & 2 != 0) '${context.l10n.base_url}: ${widget.baseUrl}',
        ].join(' · '),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey(selected),
            initialValue: selected,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.l10n.model),
            items: [
              for (final choice in choices.entries)
                DropdownMenuItem(
                  value: choice.key,
                  child: Text(choice.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged:
                _cmpCode(
                      () => rust_cmp
                          .cmpDropdownEnabledCode(enabled: widget.enabled)
                          .toInt(),
                    ) ==
                    0
                ? null
                : (value) {
                    if (_cmpCode(
                          () => rust_cmp
                              .cmpChangeCode(
                                valueNull: value == null,
                                valueEqualsSelected: value == selected,
                              )
                              .toInt(),
                        ) ==
                        0) {
                      return;
                    }
                    final route = (jsonDecode(value!) as List).cast<String>();
                    widget.onChanged(route[1], route[0]);
                  },
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.cron_model_notice,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_cmpCode(
                () => rust_cmp
                    .cmpProgressCode(
                      stateCode: _cmpStateCode(snapshot.connectionState),
                    )
                    .toInt(),
              ) ==
              1)
            LinearProgressIndicator(semanticsLabel: context.l10n.loading),
          if (_cmpCode(
                () =>
                    rust_cmp.cmpErrorCode(hasError: snapshot.hasError).toInt(),
              ) ==
              1) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                context.l10n.could_not_load_models_for_this_profile(
                  snapshot.error!,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _options = widget.client.getModelOptions();
                });
              },
              child: Text(context.l10n.retry),
            ),
          ],
        ],
      );
    },
  );
}
