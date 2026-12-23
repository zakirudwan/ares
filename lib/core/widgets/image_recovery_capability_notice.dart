import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/image_recovery_capability_notice.dart' as rust_ircn;

final class _IrcnPlanError extends StateError {
  _IrcnPlanError(super.message);
}

int _ircnCode(int Function() c, int max) {
  final int v;
  try {
    v = c();
  } on _IrcnPlanError {
    rethrow;
  } catch (e) {
    throw _IrcnPlanError('ircn plan native failure: $e');
  }
  if (v < 0 || v > max) {
    throw _IrcnPlanError('ircn plan code out of range: $v (max $max)');
  }
  return v;
}

/// Why this composer cannot restore an image together with its text.
///
/// Stock canonical sends keep a frozen receipt. These two transports do not,
/// and the composer says so instead of offering a control that cannot work.
enum ImageRecoveryGap { restSse, recoveryV2 }

/// One line above a composer holding an image; tap for the full explanation. On a
/// phone with large text a full paragraph pushed the composer, its model
/// chip and the hands-free controls off the usable area.
class ImageRecoveryCapabilityNotice extends StatefulWidget {
  const ImageRecoveryCapabilityNotice({super.key, required this.gap});

  final ImageRecoveryGap gap;

  static String get restExplanation =>
      serviceStrings.rel_svc_misc_image_recovery_rest_gap;

  static String get recoveryExplanation =>
      serviceStrings.rel_svc_misc_image_recovery_companion_gap;

  @override
  State<ImageRecoveryCapabilityNotice> createState() =>
      _ImageRecoveryCapabilityNoticeState();
}

class _ImageRecoveryCapabilityNoticeState
    extends State<ImageRecoveryCapabilityNotice> {
  bool _expanded = _ircnCode(() => rust_ircn.ircnInitialExpandedCode(), 0) == 1;

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final text =
        _ircnCode(
              () => rust_ircn.ircnTextRoute(
                isRestSse: widget.gap == ImageRecoveryGap.restSse,
              ),
              1,
            ) ==
            0
        ? l.rel_svc_misc_image_recovery_rest_gap
        : l.rel_svc_misc_image_recovery_companion_gap;
    final padH = _ircnCode(
      () => rust_ircn.ircnPaddingHorizontalCode(),
      8,
    ).toDouble();
    final padV = _ircnCode(
      () => rust_ircn.ircnPaddingVerticalCode(),
      4,
    ).toDouble();
    final iconSize = _ircnCode(
      () => rust_ircn.ircnIconSizeCode(),
      16,
    ).toDouble();
    final style = Theme.of(context).textTheme.bodySmall;
    return Semantics(
      container: true,
      label: text,
      onTap: () => setState(
        () => _expanded =
            _ircnCode(
              () => rust_ircn.ircnToggleExpandedCode(expanded: _expanded),
              1,
            ) ==
            1,
      ),
      button: _ircnCode(() => rust_ircn.ircnSemanticsButtonCode(), 1) == 1,
      expanded:
          _ircnCode(
            () => rust_ircn.ircnSemanticsExpandedCode(expanded: _expanded),
            1,
          ) ==
          1,
      child: InkWell(
        onTap: () => setState(
          () => _expanded =
              _ircnCode(
                () => rust_ircn.ircnToggleExpandedCode(expanded: _expanded),
                1,
              ) ==
              1,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: ExcludeSemantics(
            child: Padding(
              padding: EdgeInsets.fromLTRB(padH, padV, padH, padV),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      right: _ircnCode(
                        () => rust_ircn.ircnLeadingIconRightCode(),
                        6,
                      ).toDouble(),
                      top: _ircnCode(
                        () => rust_ircn.ircnLeadingIconTopCode(),
                        1,
                      ).toDouble(),
                    ),
                    child: Icon(
                      Icons.info_outline,
                      size: iconSize,
                      color: style?.color,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      text,
                      key: ValueKey('image-recovery-gap-${widget.gap.name}'),
                      style: style,
                      maxLines:
                          _ircnCode(
                                () => rust_ircn.ircnMaxLinesCode(
                                  expanded: _expanded,
                                ),
                                1,
                              ) ==
                              0
                          ? null
                          : 1,
                      overflow:
                          _ircnCode(
                                () => rust_ircn.ircnOverflowRoute(
                                  expanded: _expanded,
                                ),
                                1,
                              ) ==
                              0
                          ? null
                          : TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    _ircnCode(
                              () => rust_ircn.ircnTrailingIconRoute(
                                expanded: _expanded,
                              ),
                              1,
                            ) ==
                            1
                        ? Icons.expand_less
                        : Icons.expand_more,
                    size: iconSize,
                    color: style?.color,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
