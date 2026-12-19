// Ported from Ares v5.5.2. MIT, Sam Russell and contributors (see
// upstream LICENSE). The session-links switch is wired into NextGen
// settings; the typeset-maths switch still has no caller.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/render/latex_math_preference.dart';
import '../../core/services/allowed_private_hosts.dart';
import '../data/session_links.dart';
import '../../core/widgets/a11y_controls.dart';
import '../nextgen_l10n.dart';

/// "Typeset maths (LaTeX)": default on; off shows `$…$` as plain Markdown.
class NgTypesetMathsSetting extends StatelessWidget {
  const NgTypesetMathsSetting({super.key, required this.prefs});

  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: latexMathTypesetting,
    builder: (context, enabled, _) => Card(
      child: A11ySwitchTile(
        child: SwitchListTile(
          key: const ValueKey('ng-typeset-maths-setting'),
          title: Text(ngL.ng_render_typeset_maths),
          subtitle: Text(ngL.ng_render_typeset_maths_hint),
          value: enabled,
          onChanged: (value) => LatexMathPreference.set(prefs, value),
        ),
      ),
    ),
  );
}

/// "Open session links in chat": default on; off renders `@session:<id>`
/// chips and `conduit://session/` links in replies as plain/inert text.
/// Toggling applies live: the chat rebuilds and its prose cache is keyed
/// on the value, so already-rendered replies re-render both ways.
class NgSessionLinksSetting extends StatelessWidget {
  const NgSessionLinksSetting({super.key, required this.prefs});

  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: nextGenSessionLinksInChat,
    builder: (context, enabled, _) => Card(
      child: A11ySwitchTile(
        child: SwitchListTile(
          key: const ValueKey('ng-session-links-setting'),
          title: Text(ngL.ng_render_session_links),
          subtitle: Text(ngL.ng_render_session_links_hint),
          value: enabled,
          onChanged: (value) => NgSessionLinksPreference.set(prefs, value),
        ),
      ),
    ),
  );
}

/// "Allowed private hosts": exact LAN/private hosts the user opts in for
/// direct voice and the reader on this phone (https still required;
/// never server-side push fetches). Default
/// empty; only ever written here, never from a server response.
class NgAllowedPrivateHostsSetting extends StatelessWidget {
  const NgAllowedPrivateHostsSetting({super.key, required this.prefs});

  final SharedPreferences prefs;

  Future<void> _edit(BuildContext context) async {
    // The dialog owns its controller: disposing it here, right after
    // showDialog returns, races the exit animation still building
    // the TextField (used-after-dispose).
    final hosts = await showDialog<Set<String>>(
      context: context,
      builder: (_) => const _NgAllowedPrivateHostsDialog(),
    );
    if (hosts != null) {
      await AllowedPrivateHostsPreference.set(prefs, hosts);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
    valueListenable: allowedPrivateHosts,
    builder: (context, hosts, _) => Card(
      child: ListTile(
        key: const ValueKey('ng-allowed-private-hosts-setting'),
        minTileHeight: 48,
        title: Text(ngL.ng_allowed_private_hosts),
        subtitle: Text(
          hosts.isEmpty
              ? ngL.ng_allowed_private_hosts_hint
              : (hosts.toList()..sort()).join(', '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _edit(context),
      ),
    ),
  );
}

class _NgAllowedPrivateHostsDialog extends StatefulWidget {
  const _NgAllowedPrivateHostsDialog();

  @override
  State<_NgAllowedPrivateHostsDialog> createState() =>
      _NgAllowedPrivateHostsDialogState();
}

class _NgAllowedPrivateHostsDialogState
    extends State<_NgAllowedPrivateHostsDialog> {
  final _controller = TextEditingController(
    text: (allowedPrivateHosts.value.toList()..sort()).join(', '),
  );
  var _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(ngL.ng_allowed_private_hosts),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(ngL.ng_allowed_private_hosts_hint),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('ng-allowed-private-hosts-field'),
          controller: _controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: ngL.ng_allowed_private_hosts,
            hintText: '192.168.1.10, nas.home.arpa',
            errorText: _invalid ? ngL.ng_allowed_private_hosts_invalid : null,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(ngL.cancel),
      ),
      TextButton(
        key: const ValueKey('ng-allowed-private-hosts-save'),
        onPressed: () {
          final hosts = AllowedPrivateHostsPreference.parse(_controller.text);
          if (hosts == null) {
            setState(() => _invalid = true);
            return;
          }
          Navigator.pop(context, hosts);
        },
        child: Text(ngL.save),
      ),
    ],
  );
}
