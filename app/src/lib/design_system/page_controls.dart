import 'package:material_ui/material_ui.dart';

const listPageSize = 20;

class PageControls extends StatelessWidget {
  const PageControls({
    super.key,
    required this.offset,
    required this.count,
    required this.onChanged,
  });

  final int offset, count;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      TextButton(
        onPressed: offset == 0 ? null : () => onChanged(offset - listPageSize),
        child: const Text('Предыдущая'),
      ),
      TextButton(
        onPressed: count < listPageSize
            ? null
            : () => onChanged(offset + listPageSize),
        child: const Text('Следующая'),
      ),
    ],
  );
}
