import 'package:material_ui/material_ui.dart';

import '../domain/event.dart';

Color? eventCategoryColor(String? hex) =>
    hex != null && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(hex)
    ? Color(0xff000000 | int.parse(hex.substring(1), radix: 16))
    : null;

Color eventTagBackground(
  ColorScheme scheme,
  Color? categoryColor, {
  bool selected = false,
}) {
  if (categoryColor == null) {
    return selected ? scheme.secondaryContainer : scheme.surfaceContainer;
  }
  return Color.alphaBlend(
    categoryColor.withValues(alpha: selected ? .4 : .18),
    scheme.surfaceContainer,
  );
}

class EventTagBadge extends StatelessWidget {
  const EventTagBadge({super.key, required this.tag, this.filled = true});

  final EventTag tag;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = eventCategoryColor(tag.category?.color);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? eventTagBackground(scheme, color) : Colors.transparent,
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: color ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          tag.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurface),
        ),
      ),
    );
  }
}

class EventTagCategoryLabel extends StatelessWidget {
  const EventTagCategoryLabel({super.key, required this.category});

  final EventCategory category;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      if (eventCategoryColor(category.color) case final color?)
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 8),
        ),
      Expanded(
        child: Text(
          category.label,
          style: Theme.of(context).textTheme.labelLarge,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}
