// Discover: read-only catalog browse (list/detail/search).
//
// Deliberately no install/uninstall/enable, no scripted web view, no remote images,
// no network fetch and no tracking. The bundled catalog is display data
// only; entries are rendered as plain text. Installing anything remains
// a separate, unapproved product decision behind explicit consent.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../core/models/discover_catalog.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'widgets.dart';

typedef DiscoverCatalogLoader = Future<DiscoverCatalog> Function();

Future<DiscoverCatalog> loadBundledDiscoverCatalog() async {
  final raw = await rootBundle.loadString('assets/discover_catalog.json');
  if (raw.length > 256 * 1024) {
    throw const FormatException('discover catalog asset too large');
  }
  return DiscoverCatalog.fromResult(jsonDecode(raw));
}

class NgDiscoverPage extends StatefulWidget {
  const NgDiscoverPage({super.key, this.loader});

  /// Injectable for tests; defaults to the bundled asset.
  final DiscoverCatalogLoader? loader;

  @override
  State<NgDiscoverPage> createState() => _NgDiscoverPageState();
}

class _NgDiscoverPageState extends State<NgDiscoverPage> {
  DiscoverCatalog? _catalog;
  bool _failed = false;
  String _query = '';
  int _loadGeneration = 0;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    try {
      final catalog = await (widget.loader ?? loadBundledDiscoverCatalog)();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _catalog = catalog;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _failed = true);
    }
  }

  String _kindLabel(DiscoverKind kind) => switch (kind) {
    DiscoverKind.skill => ngL.ng_discover_kind_skill,
    DiscoverKind.plugin => ngL.ng_discover_kind_plugin,
    DiscoverKind.connector => ngL.ng_discover_kind_connector,
  };

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final catalog = _catalog;
    final visible = catalog?.filter(_query) ?? const <DiscoverEntry>[];
    return NgPage(
      title: ngL.ng_discover_title,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Semantics(
              liveRegion: true,
              label: ngL.ng_discover_read_only_notice,
              child: ExcludeSemantics(
                child: Text(
                  ngL.ng_discover_read_only_notice,
                  style: NgType.body.copyWith(color: c.text2),
                ),
              ),
            ),
          ),
          if (catalog != null && catalog.entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                key: const ValueKey('ng-discover-search'),
                controller: _search,
                decoration: InputDecoration(
                  hintText: ngL.ng_discover_search_hint,
                  labelText: ngL.ng_search,
                  prefixIcon: const ExcludeSemantics(child: Icon(Icons.search)),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: ngL.ng_clear,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          if (catalog != null && catalog.truncated)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                ngL.ng_discover_truncated,
                style: NgType.body.copyWith(color: c.text2),
              ),
            ),
          if (catalog != null && catalog.dropped > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                ngL.ng_discover_dropped(catalog.dropped),
                style: NgType.body.copyWith(color: c.text2),
              ),
            ),
          Expanded(child: _body(catalog, visible)),
        ],
      ),
    );
  }

  Widget _body(DiscoverCatalog? catalog, List<DiscoverEntry> visible) {
    if (_failed) {
      return NgEmpty(
        icon: Icons.cloud_off_outlined,
        title: ngL.ng_discover_load_failed,
        liveRegion: true,
        action: NgSecondaryButton(label: ngL.ng_retry, onPressed: _load),
      );
    }
    if (catalog == null) {
      return Center(
        child: CircularProgressIndicator(semanticsLabel: ngL.loading),
      );
    }
    if (catalog.entries.isEmpty) {
      return NgEmpty(
        icon: Icons.explore_outlined,
        title: ngL.ng_discover_unavailable,
        body: ngL.ng_discover_empty,
        liveRegion: true,
      );
    }
    if (visible.isEmpty) {
      return NgEmpty(
        icon: Icons.search_off_outlined,
        title: ngL.ng_discover_no_results,
        liveRegion: true,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final e = visible[i];
        final label = [
          e.name,
          _kindLabel(e.kind),
          if (e.category.isNotEmpty) e.category,
          if (e.version != null) e.version!,
          if (e.source != null) ngL.ng_discover_source_label(e.source!),
          if (e.description.isNotEmpty) e.description,
        ].join(', ');
        void open() => Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: '/discover/${e.kind.name}/${e.id}'),
            builder: (_) => _NgDiscoverDetailPage(entry: e),
          ),
        );
        return Semantics(
          key: ValueKey('ng-discover-${e.kind.name}-${e.id}'),
          button: true,
          label: label,
          onTap: open,
          child: ExcludeSemantics(
            child: NgCard(
              onTap: open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    CircleAvatar(
                      child: Text(
                        e.name.isEmpty
                            ? '?'
                            : e.name.characters.first.toUpperCase(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NgType.body,
                          ),
                          Text(
                            [
                              _kindLabel(e.kind),
                              if (e.category.isNotEmpty) e.category,
                              if (e.version != null) e.version!,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (e.description.isNotEmpty)
                            Text(
                              e.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NgDiscoverDetailPage extends StatelessWidget {
  const _NgDiscoverDetailPage({required this.entry});

  final DiscoverEntry entry;

  @override
  Widget build(BuildContext context) {
    final kind = switch (entry.kind) {
      DiscoverKind.skill => ngL.ng_discover_kind_skill,
      DiscoverKind.plugin => ngL.ng_discover_kind_plugin,
      DiscoverKind.connector => ngL.ng_discover_kind_connector,
    };
    return NgPage(
      title: entry.name,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Text(ngL.ng_discover_read_only_notice),
          const SizedBox(height: 16),
          NgCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(kind),
                if (entry.category.isNotEmpty) SelectableText(entry.category),
                if (entry.version != null) SelectableText(entry.version!),
                if (entry.author != null) SelectableText(entry.author!),
                if (entry.source != null)
                  SelectableText(ngL.ng_discover_source_label(entry.source!)),
                if (entry.tags.isNotEmpty)
                  SelectableText(entry.tags.join(' · ')),
              ],
            ),
          ),
          if (entry.description.isNotEmpty) ...[
            const SizedBox(height: 16),
            NgCard(child: SelectableText(entry.description)),
          ],
        ],
      ),
    );
  }
}
