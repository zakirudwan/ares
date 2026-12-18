// Ares branding for NextGen's launch and empty new-chat screens.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/session.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'sessions_sidebar.dart';
import 'widgets.dart';

import '../../src/rust/api/brand.dart' as rust_ngbr;

final class _NgbrPlanError extends StateError {
  _NgbrPlanError(super.message);
}

int _ngbrRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _NgbrPlanError('brand.dart plan failed: $e');
  }
}

int _ngbrCode(Object Function() call, int max) {
  final code = _ngbrRaw(call);
  if (code < 0 || code > max) {
    throw _NgbrPlanError(
      'brand.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

int _ngbrCount(Object Function() call) {
  final code = _ngbrRaw(call);
  if (code < 0) {
    throw _NgbrPlanError('brand.dart plan decline/out-of-range: $code (count)');
  }
  return code;
}

/// The black-on-white Ares mark (transparent background, black art).
const ngBrandMarkAsset = 'assets/icon/ares_mark_black.png';

/// Classic's ARES: Cinzel w700, letter spacing 6 at 22 px (0.27 em).
const double ngBrandTracking = 6 / 22;

/// Silver-white on dark themes; graphite-silver on light ones (silver-white
/// would vanish on NextGen's near-white background).
const ngBrandSilver = [Color(0xFFFFFFFF), Color(0xFFC3C7CE)];
const ngBrandGraphite = [Color(0xFF3A3D44), Color(0xFF7D828C)];

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// The logo on its own white rounded tile. Dark themes get a silver hairline
/// ring a few pixels outside the tile; light themes a hairline border.
class NgBrandLogo extends StatelessWidget {
  const NgBrandLogo({super.key, required this.size});

  /// The white tile's side, in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final mask = _ngbrCode(() => rust_ngbr.ngbrLogoMask(dark: dark), 10);
    final shadowAlpha =
        _ngbrCode(
          () => rust_ngbr.ngbrLogoShadowAlphaPermille(dark: dark),
          100,
        ) /
        1000;
    final radius = size * 0.14; // 28 at 200
    final tile = Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.07),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: mask & 1 != 0
            ? Border.all(color: const Color(0x2E0A0A1E), width: 1)
            : null,
        boxShadow: [
          if (mask & 2 != 0)
            BoxShadow(
              color: ngBrandSilver.last.withValues(alpha: shadowAlpha),
              blurRadius: size * 0.22,
            )
          else if (mask & 4 != 0)
            BoxShadow(
              color: Colors.black.withValues(alpha: shadowAlpha),
              blurRadius: size * 0.12,
              offset: Offset(0, size * 0.02),
            ),
        ],
      ),
      child: Image.asset(
        ngBrandMarkAsset,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Ares',
      ),
    );
    if (mask & 8 == 0) return tile;
    final gap = math.max(3.0, size * 0.025);
    return Container(
      padding: EdgeInsets.all(gap),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius + gap),
        border: Border.all(
          color: ngBrandSilver.last.withValues(
            alpha:
                _ngbrCode(() => rust_ngbr.ngbrLogoRingAlphaPermille(), 450) /
                1000,
          ),
          width: 1,
        ),
      ),
      child: tile,
    );
  }
}

/// ARES in Classic's Cinzel, filled with a vertical silver gradient.
class NgBrandWordmark extends StatelessWidget {
  const NgBrandWordmark({super.key, required this.size});

  /// Font size in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final colors =
        _ngbrCode(() => rust_ngbr.ngbrWordmarkPaletteCode(dark: dark), 1) == 0
        ? ngBrandSilver
        : ngBrandGraphite;
    final tracking = size * ngBrandTracking;
    return Padding(
      // Letter spacing also follows the last letter: balance it on the left
      // so the word sits on the logo's centre line.
      padding: EdgeInsets.only(left: tracking),
      child: ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (rect) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // Cinzel's caps span about 16% to 74% of the 1.15 line box: the
          // gradient runs from cap top to baseline.
          stops: const [0.16, 0.74],
          colors: colors,
        ).createShader(rect),
        child:
            _ngbrCode(() => rust_ngbr.ngbrWordmarkExcludeSemanticsCode(), 1) ==
                1
            ? ExcludeSemantics(child: _wordmarkText(tracking))
            : _wordmarkText(tracking),
      ),
    );
  }

  Widget _wordmarkText(double tracking) {
    return Text(
      'ARES',
      textScaler: TextScaler.noScaling,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: 'Cinzel',
        fontWeight: FontWeight.w700,
        letterSpacing: tracking,
        fontSize: size,
        height: 1.15,
        color: Colors.white,
      ),
    );
  }
}

/// Logo above wordmark, or beside it when [horizontal] (the compact lockup
/// the new-chat screen falls back to when the keyboard leaves little room).
class NgBrandMark extends StatelessWidget {
  const NgBrandMark({
    super.key,
    required this.logoSize,
    required this.wordSize,
    this.gap,
    this.horizontal = false,
  });

  final double logoSize;
  final double wordSize;
  final double? gap;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final space =
        _ngbrCode(() => rust_ngbr.ngbrMarkGapRoute(hasGap: gap != null), 1) == 1
        ? gap!
        : logoSize * 0.13;
    if (_ngbrCode(
          () => rust_ngbr.ngbrMarkOrientationCode(horizontal: horizontal),
          1,
        ) ==
        1) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgBrandLogo(size: logoSize),
          SizedBox(width: space),
          NgBrandWordmark(size: wordSize),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgBrandLogo(size: logoSize),
        SizedBox(height: space),
        NgBrandWordmark(size: wordSize),
      ],
    );
  }
}

/// The large Ares brand at the top of first-run setup, in either interface:
/// logo above ARES, larger on tablets and desktops. Short windows (small or
/// landscape phones, short desktop windows) get the one-line lockup so the
/// setup form stays near the fold. Scaled down rather than overflowing a
/// narrow window. The wordmark is a logo, so it ignores text scaling; the
/// setup copy below it still scales.
class NgSetupBrandHeader extends StatelessWidget {
  const NgSetupBrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final NgBrandMark mark;
        switch (_ngbrCode(
          () => rust_ngbr.ngbrSetupHeaderCode(
            heightLt700: height < 700,
            maxWidthGe600: constraints.maxWidth >= 600,
          ),
          2,
        )) {
          case 0:
            mark = const NgBrandMark(
              logoSize: 56,
              wordSize: 34,
              gap: 14,
              horizontal: true,
            );
          case 1:
            mark = const NgBrandMark(logoSize: 128, wordSize: 48, gap: 18);
          default:
            mark = const NgBrandMark(logoSize: 96, wordSize: 38, gap: 14);
        }
        return Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: mark),
        );
      },
    );
  }
}

/// The brand above a new chat's greeting, sized to the room it has: the
/// stacked brand (logo 72, ARES 28) when there is space, a one-line lockup
/// when the keyboard is up, nothing when even that would push the greeting
/// out of view. Never taller than the pane, so the composer stays put.
Widget? ngNewChatBrand(double height, {double textScale = 1}) {
  // Reserve room for the sparkle, wrapping project greeting and body first.
  final greeting = 220.0 * textScale;
  switch (_ngbrCode(
    () => rust_ngbr.ngbrNewChatBrandCode(
      fitsStacked: height >= greeting + 165,
      fitsCompact: height >= greeting + 72,
    ),
    2,
  )) {
    case 0:
      return const NgBrandMark(logoSize: 72, wordSize: 28, gap: 12);
    case 1:
      return const NgBrandMark(
        logoSize: 36,
        wordSize: 24,
        gap: 12,
        horizontal: true,
      );
    default:
      return null;
  }
}

/// What NextGen shows on launch until a chat is opened or started.
class NgBrandLanding extends StatelessWidget {
  const NgBrandLanding({
    super.key,
    required this.sessions,
    required this.docked,
    required this.onNewChat,
    required this.onOpen,
    required this.onOpenChats,
    this.recentCount = 4,
  });

  final NgSessionsModel sessions;

  /// The sidebar sits beside this pane (wide windows): it already lists the
  /// chats, so the landing only offers New chat.
  final bool docked;
  final VoidCallback onNewChat;
  final ValueChanged<Session> onOpen;
  final VoidCallback onOpenChats;
  final int recentCount;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final mask = _ngbrCode(() => rust_ngbr.ngbrLandingMask(docked: docked), 14);
    return ColoredBox(
      color: c.background,
      child: NgGlow(
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: _ngbrCode(
                      () => rust_ngbr.ngbrLandingVerticalPaddingCode(
                        docked: docked,
                      ),
                      40,
                    ).toDouble(),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _ngbrCode(
                        () => rust_ngbr.ngbrLandingMaxWidthCode(docked: docked),
                        380,
                      ).toDouble(),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: NgBrandMark(
                            logoSize: _ngbrCode(
                              () => rust_ngbr.ngbrLandingLogoSizeCode(
                                docked: docked,
                              ),
                              240,
                            ).toDouble(),
                            wordSize: _ngbrCode(
                              () => rust_ngbr.ngbrLandingWordSizeCode(
                                docked: docked,
                              ),
                              80,
                            ).toDouble(),
                            gap: _ngbrCode(
                              () =>
                                  rust_ngbr.ngbrLandingGapCode(docked: docked),
                              30,
                            ).toDouble(),
                          ),
                        ),
                        SizedBox(
                          height: _ngbrCode(
                            () =>
                                rust_ngbr.ngbrLandingSpacerCode(docked: docked),
                            44,
                          ).toDouble(),
                        ),
                        NgPrimaryButton(
                          key: const ValueKey('ng-brand-new-chat'),
                          label: ngL.ng_new_chat,
                          icon: Icons.edit_square,
                          onPressed: onNewChat,
                        ),
                        if (mask & 1 != 0) ...[
                          SizedBox(
                            height: _ngbrCode(
                              () => rust_ngbr.ngbrLandingBranchSpacerCode(
                                docked: docked,
                              ),
                              14,
                            ).toDouble(),
                          ),
                          Text(
                            ngL.ng_brand_sidebar_hint,
                            textAlign: TextAlign.center,
                            style: NgType.bodySmall.copyWith(
                              color: c.textMuted,
                            ),
                          ),
                        ],
                        if (mask & 2 != 0) ...[
                          SizedBox(
                            height: _ngbrCode(
                              () => rust_ngbr.ngbrLandingBranchSpacerCode(
                                docked: docked,
                              ),
                              14,
                            ).toDouble(),
                          ),
                          NgSecondaryButton(
                            key: const ValueKey('ng-brand-open-chat'),
                            label: ngL.ng_brand_open_chat,
                            icon: Icons.view_sidebar_outlined,
                            onPressed: onOpenChats,
                          ),
                        ],
                        if (mask & 4 != 0)
                          _Recent(
                            sessions: sessions,
                            count: recentCount,
                            onOpen: onOpen,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (mask & 8 != 0)
                PositionedDirectional(
                  top: 4,
                  start: 4,
                  child: IconButton(
                    key: const ValueKey('ng-sidebar-button'),
                    tooltip: ngL.ng_chats,
                    color: c.text2,
                    icon: const Icon(Icons.view_sidebar_outlined),
                    onPressed: onOpenChats,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The few most recent chats, one tap to open.
class _Recent extends StatelessWidget {
  const _Recent({
    required this.sessions,
    required this.count,
    required this.onOpen,
  });

  final NgSessionsModel sessions;
  final int count;
  final ValueChanged<Session> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return ListenableBuilder(
      listenable: sessions,
      builder: (context, _) {
        final recent = sessions.sessions
            .where(sessions.includesChat)
            .take(_ngbrCount(() => rust_ngbr.ngbrRecentTakeCount(count: count)))
            .toList();
        if (_ngbrCode(
              () => rust_ngbr.ngbrRecentRoute(isEmpty: recent.isEmpty),
              1,
            ) ==
            0) {
          return const SizedBox(height: 0);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            NgSectionLabel(ngL.ng_brand_recent),
            NgCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, s) in recent.indexed) ...[
                    if (_ngbrCode(
                          () => rust_ngbr.ngbrRecentDividerRoute(index: i),
                          1,
                        ) ==
                        1)
                      Divider(height: 1, thickness: 1, color: c.stroke),
                    Semantics(
                      button: true,
                      label:
                          '${ngSessionTitle(s)} · ${ngAgo(ngSessionTime(s))}',
                      onTap: () => onOpen(s),
                      child: ExcludeSemantics(
                        child: InkWell(
                          key: ValueKey('ng-brand-recent-${s.id}'),
                          onTap: () => onOpen(s),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 13,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.chat_bubble_outline,
                                    size: 17,
                                    color: c.text3,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      ngSessionTitle(s),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.label.copyWith(
                                        color: c.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    ngAgo(ngSessionTime(s)),
                                    style: NgType.caption.copyWith(
                                      color: c.text3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
