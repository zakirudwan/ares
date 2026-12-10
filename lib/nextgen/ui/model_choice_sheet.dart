// The gateway's models as a searchable list, each with its price and what it
// can do. The Models page uses it to choose a default, a fallback or a
// helper-task model, and to look through one provider's models.
import 'package:flutter/material.dart';

import '../data/model_catalog.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'model_sheet.dart' show ngEfforts;
import 'widgets.dart';

import '../../src/rust/api/model_choice_sheet.dart' as rust_mcs;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _mcsBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMcs();
    return f();
  }
}

int _mcsInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMcs();
    return f();
  }
}

bool _mcsInit = false;
void _noteMcs() {
  if (!_mcsInit) {
    _mcsInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// What was tapped in the sheet.
sealed class NgModelPick {
  const NgModelPick();
}

class NgPickModel extends NgModelPick {
  const NgPickModel(this.provider, this.model);
  final String provider;
  final String model;
}

/// "Uses the default model".
class NgPickDefault extends NgModelPick {
  const NgPickDefault();
}

/// A thinking level; null is the level the default model uses.
class NgPickEffort extends NgModelPick {
  const NgPickEffort(this.effort);
  final String? effort;
}

/// `$3.00 in · $15.00 out per 1M tokens`, or null when no price is known.
String? ngPriceLine(NgModelPrice? price) {
  String show(String v) => v == 'free' ? ngL.ng_models_free : v;
  final code = _mcsInt(
    () => rust_mcs.mcsPriceCode(
      present: price != null,
      free: price?.free ?? false,
      inputPresent: price?.input.isNotEmpty ?? false,
      outputPresent: price?.output.isNotEmpty ?? false,
      inputEqFree: price?.input == 'free',
      outputEqFree: price?.output == 'free',
    ),
    () => price == null
        ? 0
        : price.free
        ? 1
        : price.input.isNotEmpty && price.output.isNotEmpty
        ? 2
        : price.input.isEmpty && price.output.isEmpty
        ? 0
        : (price.input.isNotEmpty ? price.input : price.output) == 'free'
        ? 1
        : 3,
  );
  if (code == 0) return null;
  if (code == 1) return ngL.ng_models_free;
  if (code == 2) {
    return ngL.ng_models_price_pair(show(price!.input), show(price.output));
  }
  final one = _mcsBool(
        () => rust_mcs.mcsPriceSingleFromInput(
          inputPresent: price!.input.isNotEmpty,
        ),
        () => price!.input.isNotEmpty,
      )
      ? price!.input
      : price!.output;
  return ngL.ng_models_per_million(one);
}

/// Opens the list. With [selectable] off it only shows [onlyProvider]'s
/// models. [taken] holds `provider/model` keys that cannot be picked again.
Future<NgModelPick?> showNgModelChoice(
  BuildContext context, {
  required NgModelCatalog catalog,
  required String title,
  String? subtitle,
  String? selectedProvider,
  String? selectedModel,
  bool selectable = true,
  String? onlyProvider,
  bool offerDefault = false,
  bool offerEffort = false,
  String? effort,
  Set<String> taken = const {},
}) => showNgSheet<NgModelPick>(
  context,
  builder: (_) => _ModelChoiceSheet(
    catalog: catalog,
    title: title,
    subtitle: subtitle,
    selectedProvider: selectedProvider,
    selectedModel: selectedModel,
    selectable: selectable,
    onlyProvider: onlyProvider,
    offerDefault: offerDefault,
    offerEffort: offerEffort,
    effort: effort,
    taken: taken,
  ),
);

class _ModelChoiceSheet extends StatefulWidget {
  const _ModelChoiceSheet({
    required this.catalog,
    required this.title,
    required this.subtitle,
    required this.selectedProvider,
    required this.selectedModel,
    required this.selectable,
    required this.onlyProvider,
    required this.offerDefault,
    required this.offerEffort,
    required this.effort,
    required this.taken,
  });

  final NgModelCatalog catalog;
  final String title;
  final String? subtitle;
  final String? selectedProvider;
  final String? selectedModel;
  final bool selectable;
  final String? onlyProvider;
  final bool offerDefault;
  final bool offerEffort;
  final String? effort;
  final Set<String> taken;

  @override
  State<_ModelChoiceSheet> createState() => _ModelChoiceSheetState();
}

class _ModelChoiceSheetState extends State<_ModelChoiceSheet> {
  String _query = '';
  String? _providerFilter;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final only = widget.onlyProvider;
    final providers = [
      for (final p in widget.catalog.providers)
        if (_mcsBool(
          () => rust_mcs.mcsProviderIncluded(
            onlyPresent: only != null,
            slugEqOnly: only != null && p.slug == only,
            selectable: widget.selectable,
            gatewayOnly: p.gatewayOnly,
            modelsPresent: p.models.isNotEmpty,
          ),
          () => only != null
              ? p.slug == only
              : widget.selectable
              ? !p.gatewayOnly && p.models.isNotEmpty
              : p.models.isNotEmpty,
        ))
          p,
    ];
    final visible = [
      for (final p in providers)
        if (_mcsBool(
          () => rust_mcs.mcsProviderVisible(
            filterPresent: _providerFilter != null,
            slugEqFilter:
                _providerFilter != null && p.slug == _providerFilter,
          ),
          () => _providerFilter == null || p.slug == _providerFilter,
        ))
          p,
    ];
    final q = _query.toLowerCase();
    bool matches(NgCatalogProvider p, NgCatalogModel m) => _mcsBool(
      () => rust_mcs.mcsMatch(
        qEmpty: q.isEmpty,
        idContains: q.isNotEmpty && m.id.toLowerCase().contains(q),
        nameContains: q.isNotEmpty && p.name.toLowerCase().contains(q),
        slugContains: q.isNotEmpty && p.slug.toLowerCase().contains(q),
      ),
      () =>
          q.isEmpty ||
          m.id.toLowerCase().contains(q) ||
          p.name.toLowerCase().contains(q) ||
          p.slug.toLowerCase().contains(q),
    );

    Widget tile(NgCatalogProvider p, NgCatalogModel m) {
      final current = _mcsBool(
        () => rust_mcs.mcsCurrent(
          modelEq: widget.selectedModel == m.id,
          providerEq: widget.selectedProvider == p.slug,
        ),
        () =>
            widget.selectedModel == m.id && widget.selectedProvider == p.slug,
      );
      final enabled = _mcsBool(
        () => rust_mcs.mcsEnabled(
          selectable: widget.selectable,
          gatewayOnly: p.gatewayOnly,
          locked: m.locked,
          takenContains: widget.taken.contains('${p.slug}/${m.id}'),
        ),
        () =>
            widget.selectable &&
            !p.gatewayOnly &&
            !m.locked &&
            !widget.taken.contains('${p.slug}/${m.id}'),
      );
      final price = ngPriceLine(m.price);
      final pills = [
        if (_mcsBool(() => rust_mcs.mcsPillShown(flag: m.fast), () => m.fast))
          NgPill(ngL.ng_models_fast),
        if (_mcsBool(() => rust_mcs.mcsPillShown(flag: m.locked), () => m.locked))
          NgPill(ngL.ng_models_plan_locked, tone: NgTone.warning),
        if (_mcsBool(() => rust_mcs.mcsPillShown(flag: m.limited), () => m.limited))
          NgPill(ngL.ng_models_rate_limited, tone: NgTone.warning),
      ];
      return ListTile(
        key: ValueKey('ng-choice-${p.slug}/${m.id}'),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        leading:
            _mcsBool(
              () => rust_mcs.mcsLeadingShown(selectable: widget.selectable),
              () => widget.selectable,
            )
            ? Icon(
                _mcsBool(
                      () => rust_mcs.mcsLeadingCurrent(current: current),
                      () => current,
                    )
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                size: 20,
                color:
                    _mcsBool(
                      () => rust_mcs.mcsLeadingCurrent(current: current),
                      () => current,
                    )
                    ? c.accent
                    : c.text3,
              )
            : null,
        title: Text(
          m.id,
          style: NgType.label.copyWith(
            color:
                _mcsBool(
                  () => rust_mcs.mcsTitleBright(
                    enabled: enabled,
                    selectable: widget.selectable,
                  ),
                  () => enabled || !widget.selectable,
                )
                ? c.text
                : c.text3,
          ),
        ),
        subtitle:
            !_mcsBool(
              () => rust_mcs.mcsSubtitlePresent(
                pricePresent: price != null,
                pillsPresent: pills.isNotEmpty,
              ),
              () => price != null || pills.isNotEmpty,
            )
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_mcsBool(() => rust_mcs.mcsSubtitlePriceShown(pricePresent: price != null), () => price != null))
                      Text(
                        price!,
                        style: NgType.caption.copyWith(color: c.text3),
                      ),
                    if (_mcsBool(() => rust_mcs.mcsSubtitlePillsShown(pillsPresent: pills.isNotEmpty), () => pills.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(spacing: 6, runSpacing: 4, children: pills),
                      ),
                  ],
                ),
              ),
        onTap: enabled
            ? () => Navigator.pop(context, NgPickModel(p.slug, m.id))
            : null,
      );
    }

    final anyMatch = _mcsBool(
      () => rust_mcs.mcsAnyMatch(
        present: visible.any((p) => p.models.any((m) => matches(p, m))),
      ),
      () => visible.any((p) => p.models.any((m) => matches(p, m))),
    );
    final emptyCode = _mcsInt(
      () => rust_mcs.mcsEmptyCode(
        providersEmpty: providers.isEmpty,
        anyMatch: anyMatch,
      ),
      () => providers.isEmpty ? 1 : !anyMatch ? 2 : 0,
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              widget.title,
              style: NgType.title.copyWith(color: c.text),
            ),
          ),
          if (_mcsBool(
            () => rust_mcs.mcsShowSubtitle(
              present: widget.subtitle != null,
              nonempty: widget.subtitle?.isNotEmpty ?? false,
            ),
            () => widget.subtitle != null && widget.subtitle!.isNotEmpty,
          ))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                widget.subtitle!,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
            ),
          if (_mcsBool(() => rust_mcs.mcsOfferDefaultShown(offer: widget.offerDefault), () => widget.offerDefault))
            ListTile(
              key: const ValueKey('ng-choice-default'),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: Icon(
                _mcsBool(
                      () => rust_mcs.mcsDefaultSelected(
                        selectedModelNull: widget.selectedModel == null,
                      ),
                      () => widget.selectedModel == null,
                    )
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                size: 20,
                color:
                    _mcsBool(
                      () => rust_mcs.mcsDefaultSelected(
                        selectedModelNull: widget.selectedModel == null,
                      ),
                      () => widget.selectedModel == null,
                    )
                    ? c.accent
                    : c.text3,
              ),
              title: Text(
                ngL.ng_models_uses_default,
                style: NgType.label.copyWith(color: c.text),
              ),
              onTap: () => Navigator.pop(context, const NgPickDefault()),
            ),
          if (_mcsBool(() => rust_mcs.mcsOfferEffortShown(offer: widget.offerEffort), () => widget.offerEffort)) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: NgSectionLabel(ngL.ng_models_thinking_level),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  for (final (wire, label) in <(String?, String)>[
                    (null, ngL.ng_default),
                    ...ngEfforts,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('ng-choice-effort-${wire ?? 'default'}'),
                        label: Text(label),
                        selected: _mcsBool(() => rust_mcs.mcsEffortSelected(eq: widget.effort == wire), () => widget.effort == wire),
                        showCheckmark: false,
                        shape: const StadiumBorder(),
                        onSelected: (_) =>
                            Navigator.pop(context, NgPickEffort(wire)),
                      ),
                    ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
            child: TextField(
              key: const ValueKey('ng-choice-search'),
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: c.input,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: ngL.ng_search_models,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NgRadii.full),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_mcsBool(() => rust_mcs.mcsShowProviderChrome(providerCount: providers.length), () => providers.length > 1))
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: const ValueKey('ng-choice-provider-all'),
                      label: Text(ngL.ng_all),
                      selected: _mcsBool(() => rust_mcs.mcsFilterAllSelected(filterNull: _providerFilter == null), () => _providerFilter == null),
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      onSelected: (_) => setState(() => _providerFilter = null),
                    ),
                  ),
                  for (final p in providers)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('ng-choice-provider-${p.slug}'),
                        label: Text(p.name),
                        selected: _mcsBool(() => rust_mcs.mcsFilterChipSelected(eq: _providerFilter == p.slug), () => _providerFilter == p.slug),
                        showCheckmark: false,
                        shape: const StadiumBorder(),
                        onSelected: (_) => setState(() {
                          _providerFilter =
                              _mcsInt(
                                    () => rust_mcs.mcsFilterToggleCode(
                                      currentEq: _providerFilter == p.slug,
                                    ),
                                    () => _providerFilter == p.slug ? 0 : 1,
                                  ) ==
                                  0
                              ? null
                              : p.slug;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          if (emptyCode == 1)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                ngL.ng_no_providers_are_set_up_on,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
            )
          else if (emptyCode == 2)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                ngL.ng_no_models_match,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
            ),
          for (final p in visible)
            if (_mcsBool(
              () => rust_mcs.mcsSectionShown(
                present: p.models.any((m) => matches(p, m)),
              ),
              () => p.models.any((m) => matches(p, m)),
            )) ...[
              if (_mcsBool(() => rust_mcs.mcsSectionLabelShown(providerCount: providers.length), () => providers.length > 1))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NgSectionLabel(p.name),
                ),
              for (final m in p.models)
                if (_mcsBool(
                  () => rust_mcs.mcsTileShown(matched: matches(p, m)),
                  () => matches(p, m),
                ))
                  tile(p, m),
            ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
