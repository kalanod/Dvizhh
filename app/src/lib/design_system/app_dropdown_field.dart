import 'package:material_ui/material_ui.dart';

import 'app_field_frame.dart';

class AppDropdownField<T> extends StatelessWidget {
  const AppDropdownField({
    super.key,
    required this.label,
    required this.initialValue,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T? initialValue;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) => AppFieldFrame(
    enabled: onChanged != null,
    child: DropdownButtonFormField<T>(
      isExpanded: true,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: AppFieldFrame.decoration.copyWith(labelText: label),
      initialValue: initialValue,
      items: items,
      onChanged: onChanged,
    ),
  );
}
