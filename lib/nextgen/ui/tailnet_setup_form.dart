// DORMANT (Hermes Prime leaf batch, Ares v5.5.2): adopted standalone as a
// presentational form only -- NO caller constructs NgTailnetSetupForm yet,
// and this file has no sink: it never reads/sends the auth key, starts a
// tailnet node, imports tailnet runtime/transport/settings, or
// touches http/clipboard/logging. Wiring is a later, separately reviewed
// batch and stays blocked on the user's ephemeral/https decisions; an SSH
// installer route was rejected and must not be added here. Whoever wires
// this must pass a localized, sanitized [NgTailnetSetupForm.error], never a
// raw runtime exception that could echo credentials.
//
// Honest a11y debt (not complete): while busy, Semantics(enabled: false) +
// AbsorbPointer announce/block pointer input for the fields, but keyboard
// focus can still enter an NgField because NgField has no `enabled`
// parameter yet (widgets.dart is owned by the P1 a11y batch). After P1
// merges, wiring must add NgField.enabled and pass `enabled: !busy` here;
// until then do not claim busy field disabling is finished.
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/a11y_controls.dart';
import '../theme/nextgen_theme.dart';
import 'widgets.dart';

/// Pure form: painting/selecting it never reads credentials or starts a node.
class NgTailnetSetupForm extends StatelessWidget {
  const NgTailnetSetupForm({
    super.key,
    required this.available,
    required this.authKey,
    required this.controlUrl,
    required this.hostname,
    required this.ephemeral,
    required this.onEphemeral,
    required this.busy,
    required this.onConnect,
    required this.onCancel,
    this.error,
  });

  final bool available;
  final TextEditingController authKey;
  final TextEditingController controlUrl;
  final TextEditingController hostname;
  final bool ephemeral;
  final ValueChanged<bool> onEphemeral;
  final bool busy;
  final VoidCallback onConnect;
  final VoidCallback onCancel;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = NgColors.of(context);
    return NgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.tailnet_title,
              style: NgType.title.copyWith(color: c.text),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            available ? l.tailnet_acl_guidance : l.tailnet_unavailable,
            style: NgType.bodySmall.copyWith(color: c.text2),
          ),
          if (available) ...[
            const SizedBox(height: 16),
            Semantics(
              enabled: !busy,
              child: AbsorbPointer(
                absorbing: busy,
                child: Column(
                  children: [
                    NgField(
                      key: const Key('tailnet-setup-auth-key'),
                      controller: authKey,
                      label: l.tailnet_auth_key,
                      hint: l.tailnet_auth_key_hint,
                      obscure: true,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    NgField(
                      key: const Key('tailnet-setup-control-url'),
                      controller: controlUrl,
                      label: l.tailnet_control_url,
                      hint: l.tailnet_control_url_hint,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    NgField(
                      key: const Key('tailnet-setup-hostname'),
                      controller: hostname,
                      label: l.tailnet_hostname,
                      textInputAction: TextInputAction.done,
                    ),
                    A11ySwitchTile(
                      child: SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.tailnet_ephemeral),
                        subtitle: Text(l.tailnet_ephemeral_hint),
                        value: ephemeral,
                        onChanged: busy ? null : onEphemeral,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    error!,
                    key: const Key('tailnet-setup-error'),
                    style: NgType.bodySmall.copyWith(color: c.danger),
                  ),
                ),
              ),
            if (busy)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l.ng_connecting,
                    style: NgType.bodySmall.copyWith(color: c.text2),
                  ),
                ),
              ),
            NgPrimaryButton(
              key: const Key('tailnet-setup-connect'),
              label: busy ? l.ng_connecting : l.connect,
              busy: busy,
              onPressed: busy ? null : onConnect,
            ),
          ],
          TextButton(
            key: const Key('tailnet-setup-cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onCancel,
            child: Text(l.tailnet_cancel),
          ),
        ],
      ),
    );
  }
}
