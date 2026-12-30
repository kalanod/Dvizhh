import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'tab_swipe.dart';

class FloatingListPanelController extends DraggableScrollableController {
  FloatingListPanelController() {
    addListener(_publishLayout);
  }

  static const previewInset = 12.0;
  final _toolbar = ValueNotifier((expanded: false, docking: 0.0));
  final _docking = ValueNotifier(0.0);
  final _headerOpen = ValueNotifier(false);
  bool _layoutUpdateScheduled = false;
  double _compact = 0;
  double _preview = 0;
  List<double> _snapSizes = const [];
  ScrollController? _list;
  ({double opening, double docking, bool full, double? offset})?
  _beforeTemporaryCollapse;
  int _temporaryScrollRevision = 0;

  void _updateExtents(double compact, double preview) {
    _compact = compact;
    _preview = preview;
    final snapSize = preview > compact && preview < 1 ? preview : null;
    final previousSnapSize = _snapSizes.isEmpty ? null : _snapSizes.single;
    // Flutter restarts snapping when the snapSizes list instance changes.
    if (snapSize != previousSnapSize) {
      _snapSizes = snapSize == null ? const [] : List.unmodifiable([snapSize]);
    }
    _publishLayout();
  }

  bool get isExpanded => isAttached && size > _compact;

  double get dockingProgress => isAttached ? _dockingAt(size) : 0;

  Listenable get layoutChanges => _toolbar;
  Listenable get dockingChanges => _docking;

  ({double opening, double docking}) get _widthProgress =>
      (opening: isAttached ? _openingAt(size) : 0.0, docking: dockingProgress);

  double widthFor(double availableWidth) {
    final previewWidth = math.max(0.0, availableWidth - 2 * previewInset);
    final compactWidth = math.min(previewWidth, 236.0);
    final progress = _widthProgress;
    return compactWidth +
        (previewWidth - compactWidth) * progress.opening +
        (availableWidth - previewWidth) * progress.docking;
  }

  void _publishLayout() {
    final docking = dockingProgress;
    final toolbar = (expanded: isExpanded, docking: docking);
    final open = isAttached && size > _compact + .01;
    if (toolbar == _toolbar.value && open == _headerOpen.value) return;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _toolbar.value = toolbar;
      _docking.value = docking;
      _headerOpen.value = open;
      return;
    }
    // Extent updates during sheet layout cannot rebuild sibling widgets yet.
    if (_layoutUpdateScheduled) return;
    _layoutUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_layoutUpdateScheduled) return;
      _layoutUpdateScheduled = false;
      _publishLayout();
    });
  }

  @override
  void dispose() {
    _layoutUpdateScheduled = false;
    _toolbar.dispose();
    _docking.dispose();
    _headerOpen.dispose();
    super.dispose();
  }

  double _openingAt(double extent) =>
      ((extent - _compact) / (_preview - _compact)).clamp(0, 1);

  double _dockingAt(double extent) {
    final start = _preview < 1 ? _preview : _compact;
    return ((extent - start) / (1 - start)).clamp(0, 1);
  }

  double? get idleListOffset {
    final list = _list;
    if (list == null ||
        !list.hasClients ||
        list.position.isScrollingNotifier.value) {
      return null;
    }
    return list.offset;
  }

  void preserveListOffset(double previous, double target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final list = _list;
      if (list == null || idleListOffset != previous) return;
      final position = list.position;
      if (!position.hasContentDimensions) return;
      final adjusted = target.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (adjusted != previous) position.jumpTo(adjusted);
    });
  }

  void scrollToStart() {
    _temporaryScrollRevision++;
    final list = _list;
    if (list != null && list.hasClients && list.offset != 0) list.jumpTo(0);
  }

  void collapseTemporarily(BuildContext context) {
    if (!isAttached || _beforeTemporaryCollapse != null || size <= _compact) {
      return;
    }
    _temporaryScrollRevision++;
    final list = _list;
    _beforeTemporaryCollapse = (
      offset: list != null && list.hasClients ? list.offset : null,
      opening: _openingAt(size),
      docking: _preview == 1 ? 0 : dockingProgress,
      full: size >= .999,
    );
    _move(context, _compact);
  }

  Future<void> restoreTemporaryCollapse(BuildContext context) async {
    final previous = _beforeTemporaryCollapse;
    _beforeTemporaryCollapse = null;
    if (previous == null || !isAttached) return;
    final target = previous.full
        ? 1.0
        : _compact +
              (_preview - _compact) * previous.opening +
              (1 - _preview) * previous.docking;
    final revision = _temporaryScrollRevision;
    await _move(context, target);
    final offset = previous.offset;
    if (offset == null || !isAttached || revision != _temporaryScrollRevision) {
      return;
    }

    // The expanded rows regain their height during layout after the move.
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!isAttached ||
          revision != _temporaryScrollRevision ||
          (size - target).abs() > .001) {
        return;
      }
      final current = idleListOffset;
      if (current == null || current == offset) return;
      final position = _list!.position;
      if (!position.hasContentDimensions) return;
      final restored = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (restored != current) position.jumpTo(restored);
    });
    binding.ensureVisualUpdate();
  }

  Future<void> collapse(BuildContext context) async {
    if (!isAttached) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      reset();
      return;
    }
    if (size > _compact) await _move(context, _compact);
    if (isAttached && size <= _compact) reset();
  }

  void showPreview(BuildContext context) {
    if (isAttached && size < _preview) _move(context, _preview);
  }

  void showFull(BuildContext context) {
    if (isAttached && size < 1) _move(context, 1);
  }

  Future<void> _move(BuildContext context, double extent) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      jumpTo(extent);
    } else {
      await animateTo(
        extent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }
}

class FloatingListPanel extends StatelessWidget {
  const FloatingListPanel({
    super.key,
    required this.controller,
    required this.title,
    required this.previewBodyHeight,
    required this.restingBottomInset,
    required this.slivers,
    this.filter,
  });

  static const headerHeight = 60.0;
  final FloatingListPanelController controller;
  final String title;
  final double previewBodyHeight;
  final double restingBottomInset;
  final List<Widget> slivers;
  final Widget? filter;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      if (height <= headerHeight + restingBottomInset) {
        return const SizedBox.shrink();
      }
      final compact = (headerHeight + restingBottomInset) / height;
      final preview = math.min(
        (headerHeight + restingBottomInset + previewBodyHeight) / height,
        1.0,
      );
      controller._updateExtents(compact, preview);
      final colors = Theme.of(context).colorScheme;

      return DraggableScrollableSheet(
        controller: controller,
        initialChildSize: compact,
        minChildSize: compact,
        maxChildSize: 1,
        shouldCloseOnMinExtent: false,
        snap: true,
        snapSizes: controller._snapSizes,
        snapAnimationDuration: const Duration(milliseconds: 240),
        builder: (context, scrollController) {
          controller._list = scrollController;
          return AnimatedBuilder(
            animation: controller,
            builder: (context, child) {
              final extent = controller.isAttached ? controller.size : compact;
              final docking = controller._dockingAt(extent);
              final width = controller.widthFor(constraints.maxWidth);
              // Reveal the preview inside the clipped surface without reflowing
              // every paragraph as the compact handle widens.
              final contentWidth = math.max(
                width,
                constraints.maxWidth -
                    2 * FloatingListPanelController.previewInset,
              );
              return Padding(
                padding: EdgeInsets.only(
                  bottom: restingBottomInset * (1 - docking),
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    width: width,
                    height: double.infinity,
                    child: Material(
                      key: const ValueKey('floating-list-surface'),
                      animationDuration: Duration.zero,
                      color: colors.surface,
                      elevation: 8.0 * (1 - docking),
                      shadowColor: colors.shadow.withValues(alpha: .28),
                      borderRadius: BorderRadius.circular(26.0 * (1 - docking)),
                      clipBehavior: Clip.antiAlias,
                      child: OverflowBox(
                        minWidth: contentWidth,
                        maxWidth: contentWidth,
                        child: child,
                      ),
                    ),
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
                    builder: (context, header) => Center(
                      child: SizedBox(
                        width: controller.widthFor(constraints.maxWidth),
                        child: header,
                      ),
                    ),
                    child: AnimatedBuilder(
                      animation: controller._headerOpen,
                      builder: (context, _) {
                        final open =
                            controller.isAttached &&
                            controller.size > compact + .01;
                        return _PanelHeader(
                          title: title,
                          filter: open ? filter : null,
                          open: open,
                          onTap: () {
                            if (open) {
                              controller.collapse(context);
                            } else {
                              controller.showPreview(context);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ),
                ...slivers,
              ],
            ),
          );
        },
      );
    },
  );
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.title,
    required this.filter,
    required this.open,
    required this.onTap,
  });

  final String title;
  final Widget? filter;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TabSwipeBoundary(
      child: Material(
        color: theme.colorScheme.surface,
        child: SizedBox(
          height: FloatingListPanel.headerHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                expanded: open,
                child: InkWell(
                  onTap: onTap,
                  child: Center(
                    child: Text(title, style: theme.textTheme.titleSmall),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 30,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              if (filter != null)
                PositionedDirectional(
                  end: 8,
                  top: 8,
                  bottom: 0,
                  child: Center(child: filter),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
