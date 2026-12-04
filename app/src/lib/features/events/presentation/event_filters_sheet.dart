import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_date.dart';
import '../../../design_system/app_dropdown_field.dart';
import '../../../design_system/app_field_frame.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../domain/event_repository.dart';
import 'event_providers.dart';
import 'event_tag_category_label.dart';

Future<EventQuery?> showEventFiltersSheet(
  BuildContext context,
  EventQuery initial,
) {
  final navigator = Navigator.of(context);
  final localizations = MaterialLocalizations.of(context);
  // Use one controller for the route transition and the draggable sheet.
  final animationController = BottomSheet.createAnimationController(navigator);
  final route = ModalBottomSheetRoute<EventQuery>(
    builder: (context) => EventFiltersSheet(
      initial: initial,
      animationController: animationController,
    ),
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    barrierLabel: localizations.scrimLabel,
    barrierOnTapHint: localizations.scrimOnTapHint(
      localizations.bottomSheetLabel,
    ),
    modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
    isScrollControlled: true,
    enableDrag: false,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    transitionAnimationController: animationController,
    sheetAnimationStyle: const AnimationStyle(
      curve: Curves.linear,
      reverseCurve: Curves.linear,
    ),
  );
  final result = navigator.push(route);
  unawaited(route.completed.whenComplete(animationController.dispose));
  return result;
}

class EventFiltersSheet extends ConsumerStatefulWidget {
  const EventFiltersSheet({
    super.key,
    required this.initial,
    required this.animationController,
  });

  final EventQuery initial;
  final AnimationController animationController;

  @override
  ConsumerState<EventFiltersSheet> createState() => _EventFiltersSheetState();
}

class _EventFiltersSheetState extends ConsumerState<EventFiltersSheet> {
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

  String? _dateOnly(DateTime? date) => date?.toIso8601String().split('T').first;

  void _apply() => Navigator.of(context).pop<EventQuery>((
    text: widget.initial.text,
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
  Widget build(BuildContext context) {
    final content = _buildContent(context);
    return BottomSheet(
      animationController: widget.animationController,
      showDragHandle: true,
      onClosing: _apply,
      builder: (context) => content,
    );
  }

  Widget _buildContent(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        primary: false,
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text('Фильтры', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppFieldFrame.spacing),
          AsyncContent(
            value: ref.watch(eventTagCatalogProvider),
            retry: () => ref.invalidate(eventTagCatalogProvider),
            builder: (groups) => AppDropdownField<String>(
              label: 'Тематика',
              initialValue:
                  groups.any((group) => group.tags.any((tag) => tag.id == _tag))
                  ? _tag
                  : '',
              items: [
                const DropdownMenuItem(value: '', child: Text('Все тематики')),
                for (final group in groups) ...[
                  if (group.category case final category?)
                    DropdownMenuItem<String>(
                      enabled: false,
                      child: EventTagCategoryLabel(category: category),
                    ),
                  for (final tag in group.tags)
                    DropdownMenuItem(
                      value: tag.id,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 16),
                        child: Text(tag.label, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                ],
              ],
              onChanged: (value) =>
                  _tag = value?.isEmpty == true ? null : value,
            ),
          ),
          const SizedBox(height: AppFieldFrame.spacing),
          AppDropdownField<String>(
            label: 'Сортировка',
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
          const SizedBox(height: AppFieldFrame.spacing),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              _date == null
                  ? 'Все даты'
                  : '${appCompactDate(_date!.start)} — ${appCompactDate(_date!.end)}',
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
          const SizedBox(height: AppFieldFrame.spacing),
          AppSegmentedControl<bool>(
            label: 'Цена',
            options: const {false: 'Любая', true: 'Бесплатно'},
            value: _free,
            onChanged: (value) => setState(() => _free = value),
          ),
          const SizedBox(height: AppFieldFrame.spacing),
          AppSegmentedControl<bool>(
            label: 'Наличие мест',
            options: const {false: 'Все события', true: 'Есть места'},
            value: _available,
            onChanged: (value) => setState(() => _available = value),
          ),
          const SizedBox(height: AppFieldFrame.spacing),
          FilledButton(onPressed: _apply, child: const Text('Применить')),
          TextButton(
            onPressed: () => Navigator.of(context).pop<EventQuery>((
              text: widget.initial.text,
              tagId: defaultEventQuery.tagId,
              dateFrom: defaultEventQuery.dateFrom,
              dateTo: defaultEventQuery.dateTo,
              freeOnly: defaultEventQuery.freeOnly,
              availableOnly: defaultEventQuery.availableOnly,
              sort: defaultEventQuery.sort,
            )),
            child: const Text('Сбросить фильтры'),
          ),
        ],
      ),
    ),
  );
}
