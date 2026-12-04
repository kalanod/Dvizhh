import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/async_content.dart';
import '../../../../design_system/floating_list_panel.dart';
import '../../../../design_system/tab_swipe.dart';
import '../../domain/event.dart';
import '../event_time.dart';
import 'map_cover_media.dart';

class EventMapList extends StatefulWidget {
  const EventMapList({
    super.key,
    required this.entries,
    required this.panel,
    required this.onEvent,
    required this.onHold,
    required this.onRetry,
    this.error,
    this.loading = false,
  });

  final List<Event> entries;
  final FloatingListPanelController panel;
  final ValueChanged<Event> onEvent, onHold;
  final VoidCallback onRetry;
  final Object? error;
  final bool loading;

  static double rowHeightOf(BuildContext context, {double expansion = 0}) {
    final lineHeight = _lineHeightOf(context);
    return _compactRowHeight(lineHeight) + 2 * lineHeight * expansion;
  }

  @override
  State<EventMapList> createState() => _EventMapListState();
}

class _EventMapListState extends State<EventMapList> {
  late Map<String, int> _indices = _index(widget.entries);

  Map<String, int> _index(List<Event> entries) => {
    for (final (index, event) in entries.indexed) event.occurrenceId: index,
  };

  @override
  void didUpdateWidget(covariant EventMapList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.entries, widget.entries)) return;
    _indices = _index(widget.entries);
    final offset = widget.panel.idleListOffset;
    if (offset == null || offset <= 0) return;
    final height = EventMapList.rowHeightOf(
      context,
      expansion: widget.panel.dockingProgress,
    );
    final index = (offset / height).floor();
    if (index >= oldWidget.entries.length) return;
    final next = _indices[oldWidget.entries[index].occurrenceId];
    if (next != null && next != index) {
      widget.panel.preserveListOffset(offset, offset + (next - index) * height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final delegate = SliverChildBuilderDelegate(
      (context, index) {
        final event = entries[index];
        return _MapListRow(
          key: ValueKey(event.occurrenceId),
          event: event,
          onTap: () => widget.onEvent(event),
          onLongPress: () => widget.onHold(event),
        );
      },
      childCount: entries.length,
      findChildIndexCallback: (key) =>
          _indices[(key as ValueKey<String>).value],
    );

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      sliver: SliverMainAxisGroup(
        slivers: [
          ListenableBuilder(
            listenable: widget.panel,
            builder: (context, _) => SliverFixedExtentList(
              itemExtent: EventMapList.rowHeightOf(
                context,
                expansion: widget.panel.dockingProgress,
              ),
              delegate: delegate,
            ),
          ),
          if (widget.loading)
            const SliverToBoxAdapter(
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (widget.error != null)
            SliverToBoxAdapter(
              child: ListTile(
                title: Text(errorMessage(widget.error!)),
                trailing: TabSwipeBoundary(
                  child: IconButton(
                    tooltip: 'Повторить',
                    onPressed: widget.onRetry,
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              ),
            )
          else if (entries.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('В этой области нет событий'),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapListRow extends ConsumerWidget {
  const _MapListRow({
    super.key,
    required this.event,
    required this.onTap,
    required this.onLongPress,
  });

  final Event event;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final url = event.coverUrl;
    final cover = url == null
        ? null
        : ref.watch(mapCoverMediaProvider(url)).asData?.value;
    final placeholder = ColoredBox(
      color: colors.primaryContainer,
      child: Icon(
        Icons.place_outlined,
        size: 19,
        color: colors.onPrimaryContainer,
      ),
    );
    final artwork = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: cover == null
          ? placeholder
          : Image.memory(
              cover,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
    final lineHeight = _lineHeightOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: _rowGap),
      child: TabSwipeBoundary(
        child: Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(15),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final expansion = _rowExpansion(constraints, lineHeight);
                      return Center(
                        widthFactor: 1,
                        child: SizedBox.square(
                          dimension: 36 + 36 * expansion,
                          child: artwork,
                        ),
                      );
                    },
                  ),
                  Expanded(child: _MapListCopy(event: event)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapListCopy extends StatelessWidget {
  const _MapListCopy({required this.event});

  final Event event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    final titleStyle = theme.textTheme.titleSmall!.copyWith(height: 1.2);
    final detailStyle = theme.textTheme.bodySmall!.copyWith(
      color: secondary,
      height: 1.2,
    );
    final lineHeight = _lineHeightOf(context);
    final date = eventDayLabel(event);
    final naturalDateWidth = _textWidth(
      context,
      date,
      detailStyle,
    ).ceilToDouble();
    final naturalTitleWidth = _textWidth(context, event.title, titleStyle);
    final description = event.description.trim();

    return LayoutBuilder(
      builder: (context, constraints) {
        final expansion = _rowExpansion(constraints, lineHeight);
        final dateWidth = math.min(naturalDateWidth, constraints.maxWidth / 2);
        const gap = 8.0;
        final titleWidth = math.max(
          0.0,
          constraints.maxWidth - dateWidth - gap,
        );
        final titleLines = expansion > 0 && naturalTitleWidth > titleWidth
            ? 2
            : 1;
        final titleHeight = lineHeight * (1 + (titleLines - 1) * expansion);
        final descriptionLines = expansion == 0 ? 1 : 4 - titleLines;
        final descriptionHeight =
            lineHeight * (1 + (descriptionLines - 1) * expansion);

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: gap,
              children: [
                Expanded(
                  child: _RevealingText(
                    text: event.title,
                    style: titleStyle,
                    lines: titleLines,
                    lineHeight: lineHeight,
                    height: titleHeight,
                  ),
                ),
                SizedBox(
                  width: dateWidth,
                  height: lineHeight,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      date,
                      style: detailStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            _RevealingText(
              text: description,
              style: detailStyle,
              lines: descriptionLines,
              lineHeight: lineHeight,
              height: descriptionHeight,
            ),
          ],
        );
      },
    );
  }
}

class _RevealingText extends StatelessWidget {
  const _RevealingText({
    required this.text,
    required this.style,
    required this.lines,
    required this.lineHeight,
    required this.height,
  });

  final String text;
  final TextStyle style;
  final int lines;
  final double lineHeight;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ClipRect(
      child: OverflowBox(
        alignment: AlignmentDirectional.topStart,
        minHeight: lineHeight * lines,
        maxHeight: lineHeight * lines,
        child: Text(
          text,
          style: style,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

const _rowGap = 6.0;

double _compactRowHeight(double lineHeight) =>
    math.max(64.0, 24 + 2 * lineHeight);

double _rowExpansion(BoxConstraints constraints, double lineHeight) =>
    ((constraints.maxHeight + _rowGap - _compactRowHeight(lineHeight)) /
            (2 * lineHeight))
        .clamp(0, 1);

double _lineHeightOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) * 1.25;

double _textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
