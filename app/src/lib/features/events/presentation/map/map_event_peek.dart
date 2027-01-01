import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/participation.dart';
import '../event_card.dart';
import '../event_providers.dart';
import 'map_marker_hold_controller.dart';

class MapEventPeek extends ConsumerWidget {
  const MapEventPeek({
    super.key,
    required this.preview,
    required this.targetKeys,
    required this.hovered,
    required this.toolbarBottom,
  });

  final MapHoldPreview preview;
  final Map<MapPeekTarget, GlobalKey> targetKeys;
  final MapPeekTarget? hovered;
  final double toolbarBottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heldEvent = switch (preview) {
      final HeldMapEvent event => event,
      HeldMapLocation() => null,
    };
    final details = heldEvent == null
        ? null
        : heldEvent.event ??
              ref.watch(eventDetailProvider(heldEvent.id)).asData?.value;
    final title = details?.title ?? heldEvent?.title ?? 'Создать движ';
    final description = details?.description.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final cardHovered = hovered == MapPeekTarget.card;

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          const markerGap = 28.0;
          const margin = 16.0;
          final anchor = constraints.biggest.center(Offset.zero);
          final bottom =
              constraints.maxHeight -
              math.max(margin, MediaQuery.paddingOf(context).bottom);
          const actionGap = 14.0;
          final actionTop = anchor.dy + markerGap + 8;
          final actionSize = heldEvent == null
              ? 0.0
              : math.min(
                  52.0,
                  math.min(
                    (constraints.maxWidth - 2 * margin - actionGap) / 2,
                    bottom - actionTop,
                  ),
                );
          final actionsBottom = actionTop + math.max(0, actionSize);
          final above = anchor.dy - markerGap - toolbarBottom;
          final below = bottom - actionsBottom - 8;
          final placeAbove = above >= 112 || above >= below;
          final size = math.min(
            math.min(224.0, constraints.maxWidth - 2 * margin),
            placeAbove ? above : below,
          );
          final top = placeAbove
              ? anchor.dy - markerGap - size
              : actionsBottom + 8;
          final left = anchor.dx - size / 2;
          return Stack(
            children: [
              if (size > 0)
                Positioned(
                  top: top,
                  left: left,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 175),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(0, 7 * (1 - value)),
                        child: child,
                      ),
                    ),
                    child: AnimatedScale(
                      scale: cardHovered && !reduceMotion ? 1.08 : 1,
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      child: SizedBox.square(
                        key: targetKeys[MapPeekTarget.card],
                        dimension: size,
                        child: Material(
                          color: theme.colorScheme.primaryContainer,
                          elevation: cardHovered ? 14 : 8,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (details?.coverUrl case final cover?)
                                EventCover(url: cover, height: size)
                              else
                                Align(
                                  alignment: const Alignment(0, -.45),
                                  child: Icon(
                                    heldEvent == null
                                        ? Icons.add_rounded
                                        : Icons.place_outlined,
                                    size: math.min(44, size / 4),
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              if (heldEvent != null)
                                const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0x00000000),
                                        Color(0x26000000),
                                        Color(0xF2000000),
                                      ],
                                      stops: [0, .30, 1],
                                    ),
                                  ),
                                ),
                              Align(
                                alignment: heldEvent == null
                                    ? Alignment.bottomCenter
                                    : Alignment.bottomLeft,
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              color: heldEvent == null
                                                  ? theme
                                                        .colorScheme
                                                        .onPrimaryContainer
                                                  : Colors.white,
                                              fontWeight: FontWeight.w700,
                                              height: 1.15,
                                            ),
                                      ),
                                      if (details?.participationStatus ==
                                          ParticipationStatus.rejected)
                                        const Text(
                                          'Заявка отклонена',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Color(0xFFFF8787),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        )
                                      else if (description != null &&
                                          description.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: const Color(0xEFFFFFFF),
                                                height: 1.25,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (actionSize > 0)
                Positioned(
                  top: actionTop,
                  left: anchor.dx - actionSize - actionGap / 2,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 175),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(0, -7 * (1 - value)),
                        child: child,
                      ),
                    ),
                    child: Row(
                      spacing: actionGap,
                      children: [
                        _PeekAction(
                          targetKey: targetKeys[MapPeekTarget.favorite]!,
                          label: details?.isFavorite == true
                              ? 'В избранном'
                              : 'В избранное',
                          asset: 'assets/icons/favorite_outline.svg',
                          size: actionSize,
                          selected: details?.isFavorite == true,
                          hovered: hovered == MapPeekTarget.favorite,
                        ),
                        _PeekAction(
                          targetKey: targetKeys[MapPeekTarget.dismiss]!,
                          label: 'Не нравится',
                          asset: 'assets/icons/broken_heart_outline.svg',
                          size: actionSize,
                          destructive: true,
                          hovered: hovered == MapPeekTarget.dismiss,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PeekAction extends StatelessWidget {
  const _PeekAction({
    required this.targetKey,
    required this.label,
    required this.asset,
    required this.size,
    required this.hovered,
    this.selected = false,
    this.destructive = false,
  });

  final GlobalKey targetKey;
  final String label;
  final String asset;
  final double size;
  final bool hovered;
  final bool selected;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final highlight = hovered || selected;
    final background = highlight
        ? (destructive ? colors.errorContainer : colors.primaryContainer)
        : colors.surface;
    final ink = highlight
        ? (destructive ? colors.onErrorContainer : colors.onPrimaryContainer)
        : colors.onSurface;
    final motion = !MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: hovered && motion ? 1.12 : 1,
      duration: motion ? const Duration(milliseconds: 140) : Duration.zero,
      curve: Curves.easeOutCubic,
      child: SizedBox.square(
        key: targetKey,
        dimension: size,
        child: Tooltip(
          message: label,
          triggerMode: TooltipTriggerMode.manual,
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              shape: CircleBorder(
                side: BorderSide(color: colors.outlineVariant),
              ),
              color: background,
              elevation: hovered ? 8 : 4,
              child: Center(
                child: SvgPicture.asset(
                  asset,
                  width: size * .48,
                  height: size * .48,
                  colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
