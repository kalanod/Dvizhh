import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../domain/event_repository.dart';
import 'event_providers.dart';

class EventFiltersSheet extends ConsumerStatefulWidget {
  const EventFiltersSheet({super.key, required this.initial});
  final EventQuery initial;

  @override
  ConsumerState<EventFiltersSheet> createState() => _EventFiltersSheetState();
}

class _EventFiltersSheetState extends ConsumerState<EventFiltersSheet> {
  late final _text = TextEditingController(text: widget.initial.text);
  late var _tag = widget.initial.tagId;
  late var _sort = widget.initial.sort;
  late var _free = widget.initial.freeOnly;
  late var _available = widget.initial.availableOnly;
  late DateTimeRange? _date = widget.initial.dateFrom == null
      ? null
      : DateTimeRange(
          start: DateTime.parse(widget.initial.dateFrom!),
          end: DateTime.parse(
            widget.initial.dateTo ?? widget.initial.dateFrom!,
          ),
        );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String? _dateOnly(DateTime? date) => date?.toIso8601String().split('T').first;

  void _apply() => Navigator.of(context).pop<EventQuery>((
    text: _text.text.trim(),
    tagId: _tag,
    dateFrom: _dateOnly(_date?.start),
    dateTo: _dateOnly(_date?.end),
    freeOnly: _free,
    availableOnly: _available,
    sort: _sort,
  ));

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5),
      initialDateRange: _date,
    );
    if (mounted && selected != null) setState(() => _date = selected);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Поиск и фильтры',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          AppTextField(
            controller: _text,
            label: 'Название или описание',
            labelMode: AppFieldLabel.placeholder,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _apply(),
          ),
          AsyncContent(
            value: ref.watch(eventTagsProvider),
            retry: () => ref.invalidate(eventTagsProvider),
            builder: (tags) => DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Тематика'),
              initialValue: tags.any((tag) => tag.id == _tag) ? _tag : '',
              items: [
                const DropdownMenuItem(value: '', child: Text('Все тематики')),
                for (final tag in tags)
                  DropdownMenuItem(value: tag.id, child: Text(tag.label)),
              ],
              onChanged: (value) =>
                  _tag = value?.isEmpty == true ? null : value,
            ),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Сортировка'),
            initialValue: _sort,
            items: [
              const DropdownMenuItem(
                value: 'novelty',
                child: Text('Сначала новые'),
              ),
              const DropdownMenuItem(
                value: 'relevance',
                child: Text('По релевантности'),
              ),
              const DropdownMenuItem(
                value: 'start',
                child: Text('Скоро начнутся'),
              ),
              const DropdownMenuItem(
                value: 'title',
                child: Text('По названию'),
              ),
              if (_sort == 'distance')
                const DropdownMenuItem(
                  value: 'distance',
                  child: Text('По расстоянию'),
                ),
            ],
            onChanged: (value) {
              if (value != null) _sort = value;
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              _date == null
                  ? 'Все даты'
                  : '${_dateOnly(_date?.start)} — ${_dateOnly(_date?.end)}',
            ),
            onTap: _pickDate,
            trailing: _date == null
                ? const Icon(Icons.date_range)
                : IconButton(
                    tooltip: 'Сбросить даты',
                    onPressed: () => setState(() => _date = null),
                    icon: const Icon(Icons.close),
                  ),
          ),
          AppSegmentedControl<bool>(
            label: 'Цена',
            options: const {false: 'Любая', true: 'Бесплатно'},
            value: _free,
            onChanged: (value) => setState(() => _free = value),
          ),
          const SizedBox(height: 12),
          AppSegmentedControl<bool>(
            label: 'Наличие мест',
            options: const {false: 'Все события', true: 'Есть места'},
            value: _available,
            onChanged: (value) => setState(() => _available = value),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _apply, child: const Text('Применить')),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop<EventQuery>(defaultEventQuery),
            child: const Text('Сбросить фильтры'),
          ),
        ],
      ),
    ),
  );
}
