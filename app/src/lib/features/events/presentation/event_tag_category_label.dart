import 'package:material_ui/material_ui.dart';

import '../domain/event.dart';

Color? eventCategoryColor(String? hex) =>
    hex != null && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(hex)
    ? Color(0xff000000 | int.parse(hex.substring(1), radix: 16))
    : null;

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
