import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class FloatingListPanel extends StatelessWidget {
  const FloatingListPanel({
    super.key,
    required this.controller,
    required this.title,
    required this.slivers,
  });

  static const previewExtent = .43;
  final DraggableScrollableController controller;
  final String title;
  final List<Widget> slivers;

  static void moveTo(
    BuildContext context,
    DraggableScrollableController controller,
    double extent,
  ) {
    if (!controller.isAttached) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(extent);
    } else {
      controller.animateTo(
        extent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxHeight < 68) return const SizedBox.shrink();
      final compact = 60 / constraints.maxHeight;
      final preview = math.max(compact, previewExtent);
      final expanded = math.max(preview, .92);
      final wide = math.max(0.0, constraints.maxWidth - 24);
      final narrow = math.min(wide, 236.0);
      final theme = Theme.of(context);
      final colors = theme.colorScheme;

      return DraggableScrollableSheet(
        controller: controller,
        initialChildSize: compact,
        minChildSize: compact,
        maxChildSize: expanded,
        shouldCloseOnMinExtent: false,
        snap: true,
        snapSizes: [if (preview > compact && preview < expanded) preview],
        snapAnimationDuration: const Duration(milliseconds: 220),
        builder: (context, scrollController) => AnimatedBuilder(
          animation: controller,
          builder: (context, child) {
            final extent = controller.isAttached ? controller.size : compact;
            final progress = ((extent - compact) / .16).clamp(0, 1);
            return Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: narrow + (wide - narrow) * progress,
                child: Material(
                  color: colors.surface,
                  elevation: 8,
                  shadowColor: colors.shadow.withValues(alpha: .28),
                  borderRadius: BorderRadius.circular(26),
                  clipBehavior: Clip.antiAlias,
                  child: child,
                ),
              ),
            );
          },
          child: CustomScrollView(
            controller: scrollController,
            slivers: [
              PinnedHeaderSliver(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    final open =
                        controller.isAttached &&
                        controller.size > compact + .01;
                    return Material(
                      color: colors.surface,
                      child: Semantics(
                        expanded: open,
                        child: InkWell(
                          onTap: () {
                            if (open && scrollController.hasClients) {
                              scrollController.jumpTo(0);
                            }
                            moveTo(
                              context,
                              controller,
                              open ? compact : preview,
                            );
                          },
                          child: SizedBox(
                            height: 60,
                            child: Column(
                              children: [
                                const SizedBox(height: 8),
                                Container(
                                  width: 30,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: colors.outlineVariant,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.place_outlined,
                                          color: colors.primary,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            title,
                                            style: theme.textTheme.titleSmall,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Icon(
                                          open
                                              ? Icons.expand_more
                                              : Icons.expand_less,
                                          size: 22,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              ...slivers,
            ],
          ),
        ),
      );
    },
  );
}
