import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../nextgen/theme/nextgen_theme.dart';
import '../l10n/l10n.dart';
import '../../src/rust/api/settings_browser.dart' as rust_setb;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _setbBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSetb();
    return f();
  }
}

int _setbInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSetb();
    return f();
  }
}

bool _setbInit = false;
void _noteSetb() {
  if (!_setbInit) {
    _setbInit = true;
    RustLib.init().catchError((_) {});
  }
}

int _setbCategoryFallback(int i) => switch (i) {
  >= 0 && <= 3 => 6,
  >= 4 && <= 7 => 5,
  >= 8 && <= 10 => 7,
  11 => 1,
  12 => 4,
  13 => 3,
  14 || 15 => 2,
  16 || 17 => 0,
  18 || 19 => 8,
  _ => -1,
};

enum SettingsCategory {
  general,
  appearance,
  chat,
  voice,
  notifications,
  device,
  connections,
  security,
  about;

  static SettingsCategory? fromPath(String? path) {
    const segments = [
      'gateway', 'connection', 'connections', 'models', //
      'shortcuts', 'desktop', 'device', 'advanced', //
      'privacy', 'security', 'backup', 'appearance', //
      'notifications', 'voice', 'chat', 'sessions', //
      'general', 'language', 'about', 'help',
    ];
    final index = segments.indexOf(path?.split('/').last ?? '');
    final code = _setbInt(
      () => rust_setb.setbCategoryCode(segmentIndex: index),
      () => _setbCategoryFallback(index),
    );
    return code < 0 ? null : SettingsCategory.values[code];
  }

  String title(AppLocalizations l) => switch (this) {
    general => l.settings_category_general,
    appearance => l.appearance,
    chat => l.settings_category_chat,
    voice => l.voice,
    notifications => l.notifications,
    device => l.settings_category_device,
    connections => l.settings_category_connections,
    security => l.settings_category_security,
    about => l.settings_category_about,
  };

  IconData get icon => switch (this) {
    general => Icons.tune,
    appearance => Icons.palette_outlined,
    chat => Icons.chat_bubble_outline,
    voice => Icons.mic_none,
    notifications => Icons.notifications_outlined,
    device => Icons.devices_outlined,
    connections => Icons.dns_outlined,
    security => Icons.shield_outlined,
    about => Icons.help_outline,
  };
}

/// A live control group with one stable navigation target. Leaf controls keep
/// their existing widget keys and services within the group's builder.
class SettingsTarget {
  const SettingsTarget(this.id, this.title, this.key);
  final String id;
  final String Function(AppLocalizations) title;
  final Key key;
}

class SettingsItem {
  const SettingsItem({
    required this.id,
    required this.category,
    required this.title,
    required this.builder,
    this.summary,
    this.terms,
    this.targets = const [],
  });
  final String id;
  final SettingsCategory category;
  final String Function(AppLocalizations) title;
  final String Function(AppLocalizations)? summary;
  final String Function(AppLocalizations)? terms;
  final WidgetBuilder builder;
  final List<SettingsTarget> targets;
}

class SettingsBrowser extends StatefulWidget {
  const SettingsBrowser({
    super.key,
    required this.items,
    this.initialCategory,
    this.initialTarget,
  });
  final List<SettingsItem> items;
  final SettingsCategory? initialCategory;
  final String? initialTarget;

  @override
  State<SettingsBrowser> createState() => _SettingsBrowserState();
}

class _SettingsBrowserState extends State<SettingsBrowser> {
  late SettingsCategory? _category = widget.initialCategory;
  String _query = '';
  final _search = TextEditingController();
  final _targets = <String, GlobalKey>{};
  final _scroll = ScrollController();
  List<SettingsItem> get _items => widget.items;
  String get _title => context.l10n.settings;

  @override
  void initState() {
    super.initState();
    if (_setbBool(
      () => rust_setb.setbInitOpenTarget(
        targetPresent: widget.initialTarget != null,
      ),
      () => widget.initialTarget != null,
    )) {
      final target = widget.initialTarget!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openTarget(target));
    }
  }

  @override
  void didUpdateWidget(SettingsBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    final code = _setbInt(
      () => rust_setb.setbUpdateCode(
        categoryNeq: oldWidget.initialCategory != widget.initialCategory,
        targetNeq: oldWidget.initialTarget != widget.initialTarget,
        targetPresent: widget.initialTarget != null,
      ),
      () =>
          (oldWidget.initialCategory != widget.initialCategory ||
              oldWidget.initialTarget != widget.initialTarget)
          ? (widget.initialTarget != null ? 2 : 1)
          : 0,
    );
    if (code != 0) {
      _category = widget.initialCategory;
      if (code == 2) {
        final target = widget.initialTarget!;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _openTarget(target),
        );
      }
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openTarget(String id, [Key? controlKey]) {
    final matches = _items.where(
      (e) => e.id == id || e.targets.any((t) => t.id == id),
    );
    if (_setbBool(
      () => rust_setb.setbLookupNested(
        controlNull: controlKey == null,
        matchesNotEmpty: matches.isNotEmpty,
      ),
      () => controlKey == null && matches.isNotEmpty,
    )) {
      final nested = matches.first.targets.where((t) => t.id == id);
      if (_setbBool(
        () => rust_setb.setbAssignNested(nestedNotEmpty: nested.isNotEmpty),
        () => nested.isNotEmpty,
      )) {
        controlKey = nested.first.key;
      }
    }
    if (_setbBool(
      () => rust_setb.setbOpenAbort(
        mounted: mounted,
        matchesEmpty: matches.isEmpty,
      ),
      () => !mounted || matches.isEmpty,
    )) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _category = matches.first.category);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BuildContext? target = _targets[matches.first.id]?.currentContext;
      if (_setbBool(
        () => rust_setb.setbVisitNeeded(
          targetPresent: target != null,
          controlPresent: controlKey != null,
        ),
        () => target != null && controlKey != null,
      )) {
        void visit(Element element) {
          if (_setbBool(
            () => rust_setb.setbVisitMatch(
              keyEq: element.widget.key == controlKey,
            ),
            () => element.widget.key == controlKey,
          )) {
            target = element;
            return;
          }
          element.visitChildElements(visit);
        }

        (target! as Element).visitChildElements(visit);
      }
      if (_setbBool(
        () => rust_setb.setbEnsureVisible(targetPresent: target != null),
        () => target != null,
      )) {
        Scrollable.ensureVisible(
          target!,
          alignment: 0,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  void _back() {
    setState(() => _category = null);
    if (_setbBool(
      () => rust_setb.setbBackJump(hasClients: _scroll.hasClients),
      () => _scroll.hasClients,
    )) {
      _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final english = lookupAppLocalizations(const Locale('en'));
    final items = _items;
    final category = _category;
    final c = NgColors.of(context);
    final results = <({SettingsItem item, String id, String title, Key? key})>[
      for (final item in items) ...[
        if (_setbBool(
          () => rust_setb.setbItemMatch(
            contains:
                '${item.title(l)} ${item.title(english)} ${item.category.title(l)} '
                        '${item.category.title(english)} ${item.terms?.call(l) ?? ''} '
                        '${item.terms?.call(english) ?? ''}'
                    .toLowerCase()
                    .contains(_query.toLowerCase().trim()),
          ),
          () =>
              '${item.title(l)} ${item.title(english)} ${item.category.title(l)} '
                      '${item.category.title(english)} ${item.terms?.call(l) ?? ''} '
                      '${item.terms?.call(english) ?? ''}'
                  .toLowerCase()
                  .contains(_query.toLowerCase().trim()),
        ))
          (item: item, id: item.id, title: item.title(l), key: null),
        for (final target in item.targets)
          if (_setbBool(
            () => rust_setb.setbTargetMatch(
              contains: '${target.title(l)} ${target.title(english)}'
                  .toLowerCase()
                  .contains(_query.toLowerCase().trim()),
            ),
            () => '${target.title(l)} ${target.title(english)}'
                .toLowerCase()
                .contains(_query.toLowerCase().trim()),
          ))
            (
              item: item,
              id: target.id,
              title: target.title(l),
              key: target.key,
            ),
      ],
    ];
    String subtitleFor(SettingsCategory group) {
      final groupItems = items.where((e) => e.category == group).toList();
      return groupItems
          .take(
            _setbInt(
              () => rust_setb.setbSubtitleTake(count: groupItems.length),
              () => groupItems.length < 3 ? groupItems.length : 3,
            ),
          )
          .map(
            (e) =>
                _setbInt(
                      () => rust_setb.setbSummaryCode(
                        summaryPresent: e.summary != null,
                      ),
                      () => e.summary != null ? 0 : 1,
                    ) ==
                    0
                ? e.summary!(l)
                : e.title(l),
          )
          .join(' · ');
    }

    Widget row({
      required Key key,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) => Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      child: ListTile(
        key: key,
        minVerticalPadding: 16,
        minTileHeight: 64,
        leading: Icon(icon, color: c.accentText),
        title: Text(title, style: NgType.heading.copyWith(color: c.text)),
        subtitle: Text(
          subtitle,
          style: NgType.bodySmall.copyWith(color: c.text2),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
    return PopScope(
      canPop: _setbBool(
        () => rust_setb.setbCanPop(categoryNull: category == null),
        () => category == null,
      ),
      onPopInvokedWithResult: (didPop, _) {
        if (_setbBool(
          () => rust_setb.setbPopBack(
            didPop: didPop,
            categoryPresent: category != null,
          ),
          () => !didPop && category != null,
        )) {
          _back();
        }
      },
      child: Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          leading:
              _setbInt(
                    () => rust_setb.setbLeadingCode(
                      categoryNull: category == null,
                    ),
                    () => category == null ? 0 : 1,
                  ) ==
                  0
              ? null
              : BackButton(onPressed: _back),
          title: Text(
            _setbInt(
                      () => rust_setb.setbTitleCode(
                        categoryPresent: category != null,
                      ),
                      () => category != null ? 0 : 1,
                    ) ==
                    0
                ? category!.title(l)
                : _title,
            style: NgType.title.copyWith(color: c.text),
          ),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              controller: _scroll,
              key: ValueKey(
                'settings-list-${_setbInt(() => rust_setb.setbListKeyCode(categoryPresent: category != null), () => category != null ? 0 : 1) == 0 ? category!.name : 'home'}',
              ),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_setbInt(
                          () => rust_setb.setbSectionCode(
                            categoryPresent: category != null,
                          ),
                          () => category != null ? 0 : 1,
                        ) ==
                        0) ...[
                      Text(
                        _title,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 16),
                      for (final item in items.where(
                        (e) => e.category == category,
                      ))
                        Padding(
                          key: _targets.putIfAbsent(item.id, GlobalKey.new),
                          padding: const EdgeInsets.only(bottom: 16),
                          child: KeyedSubtree(
                            key: ValueKey('settings-control-${item.id}'),
                            child: Builder(builder: item.builder),
                          ),
                        ),
                    ] else ...[
                      TextField(
                        key: const ValueKey('settings-search'),
                        controller: _search,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: l.appearance_search_settings,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_setbBool(
                        () => rust_setb.setbSearchMode(
                          queryTrimNotEmpty: _query.trim().isNotEmpty,
                        ),
                        () => _query.trim().isNotEmpty,
                      )) ...[
                        if (_setbBool(
                          () => rust_setb.setbNoMatchVisible(
                            resultsEmpty: results.isEmpty,
                          ),
                          () => results.isEmpty,
                        ))
                          Text(l.appearance_no_matching_setting),
                        for (final result in results)
                          row(
                            key: ValueKey('settings-result-${result.id}'),
                            icon: result.item.category.icon,
                            title: result.title,
                            subtitle:
                                '$_title › ${result.item.category.title(l)}',
                            onTap: () =>
                                _openTarget(result.item.id, result.key),
                          ),
                      ] else
                        for (final group in SettingsCategory.values)
                          if (_setbBool(
                            () => rust_setb.setbGroupVisible(
                              any: items.any((e) => e.category == group),
                            ),
                            () => items.any((e) => e.category == group),
                          ))
                            row(
                              key: ValueKey('settings-category-${group.name}'),
                              icon: group.icon,
                              title: group.title(l),
                              subtitle: subtitleFor(group),
                              onTap: () {
                                setState(() => _category = group);
                                _scroll.jumpTo(0);
                              },
                            ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
