import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/media/media_upload.dart';
import '../../../core/platform/device_location.dart';
import '../../../design_system/app_date.dart';
import '../../../design_system/app_dropdown_field.dart';
import '../../../design_system/app_field_frame.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import '../domain/event_editor.dart';
import 'event_hero_cover.dart';
import 'event_tag_category_label.dart';
import 'event_editor_providers.dart';
import 'event_providers.dart';
import 'event_time.dart';

final _editorZoneProvider = FutureProvider.autoDispose<String>((ref) async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    return eventZone(zone).name;
  } on MissingPluginException {
    return 'UTC';
  } on PlatformException {
    return 'UTC';
  }
});

class EventEditorScreen extends ConsumerWidget {
  const EventEditorScreen({super.key, this.id, this.initialPlace});
  final String? id;
  final EventPlace? initialPlace;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: Text(id == null ? 'Создать событие' : 'Редактировать событие'),
    ),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) {
        if (account == null) {
          return const LoginPrompt(
            message: 'Войдите, чтобы создать или изменить событие.',
          );
        }
        if (id case final eventId?) {
          final provider = eventDetailProvider(eventId);
          return AsyncContent(
            value: ref.watch(provider),
            retry: () => ref.invalidate(provider),
            builder: (event) => account.id == event.organizerId
                ? _EditorForm(
                    key: ValueKey((account.id, event.id)),
                    actorId: account.id,
                    initial: event,
                    timezone: event.timezone,
                  )
                : const Center(child: Text('Редактировать может организатор.')),
          );
        }
        return AsyncContent(
          value: ref.watch(_editorZoneProvider),
          retry: () => ref.invalidate(_editorZoneProvider),
          builder: (zone) => _EditorForm(
            key: ValueKey(account.id),
            actorId: account.id,
            timezone: zone,
            initialPlace: initialPlace,
          ),
        );
      },
    ),
  );
}

class _EditorForm extends ConsumerStatefulWidget {
  const _EditorForm({
    super.key,
    required this.actorId,
    required this.timezone,
    this.initial,
    this.initialPlace,
  });
  final String actorId, timezone;
  final Event? initial;
  final EventPlace? initialPlace;

  @override
  ConsumerState<_EditorForm> createState() => _EditorFormState();
}

class _EditorFormState extends ConsumerState<_EditorForm> {
  static const _formats = {'OFFLINE': 'Очное', 'ONLINE': 'Онлайн'};

  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _description = TextEditingController(
    text: widget.initial?.description,
  );
  late final _place = TextEditingController(text: _resolved?.label);
  late final _online = TextEditingController(text: widget.initial?.onlineUrl);
  late final _registration = TextEditingController(
    text: widget.initial?.registrationUrl,
  );
  late final _price = TextEditingController(
    text: widget.initial?.priceType == 'PAID' ? widget.initial?.price : null,
  );
  late final _capacity = TextEditingController(
    text: widget.initial?.capacity?.toString(),
  );
  late final _tags =
      widget.initial?.tags.map((tag) => tag.id).toSet() ?? <String>{};
  late EventPlace? _pinnedPlace = widget.initialPlace;
  late EventPlace? _resolved = widget.initial?.place ?? _pinnedPlace;
  late DateTime _start = _local(
    widget.initial?.startsAt ?? DateTime.now().add(const Duration(days: 1)),
  );
  late DateTime? _end = widget.initial?.endsAt == null
      ? null
      : _local(widget.initial!.endsAt!);
  late bool _allDay = widget.initial?.allDay ?? false;
  late String? _format =
      _formats.containsKey(widget.initial?.format ?? 'OFFLINE')
      ? widget.initial?.format ?? 'OFFLINE'
      : null;
  late String _visibility = widget.initial?.visibility ?? 'PUBLIC';
  late String _joinPolicy = widget.initial?.joinPolicy ?? 'OPEN';
  late final _flow = EventSaveFlow(
    ref.read(eventEditorProvider),
    ref.read(mediaUploadProvider),
    widget.initial,
  );
  bool _busy = false;
  bool _lookingUpPlace = false;
  bool _resolvingMapAddress = false;
  Future<void>? _mapAddressRequest;
  String? _placeFeedback;
  String? _error;
  SelectedImage? _cover;
  bool _removeCover = false;
  bool _startEdited = false;
  bool _endEdited = false;

  @override
  void initState() {
    super.initState();
    final place = _pinnedPlace;
    if (place != null &&
        place.label.isEmpty &&
        place.latitude != null &&
        place.longitude != null) {
      _resolvingMapAddress = true;
      _mapAddressRequest = _resolveMapAddress(
        place.latitude!,
        place.longitude!,
      );
    }
  }

  Future<void> _resolveMapAddress(double latitude, double longitude) async {
    EventPlace? address;
    try {
      address = await ref
          .read(eventEditorProvider)
          .resolvePlaceAt(latitude: latitude, longitude: longitude);
    } on Exception {
      // The selected map point remains available when the address lookup fails.
    }
    if (!mounted || !_resolvingMapAddress) return;
    setState(() {
      _resolvingMapAddress = false;
      if (address != null && address.label.isNotEmpty) {
        _resolved = address;
        _place.text = address.label;
      }
    });
  }

  DateTime _local(DateTime value) => eventLocalTime(value, widget.timezone);
  String? _optional(TextEditingController field) =>
      field.text.trim().isEmpty ? null : field.text.trim();
  bool get _offline => _format == 'OFFLINE';
  bool get _usesOnline => _format == 'ONLINE';

  @override
  void dispose() {
    for (final controller in [
      _title,
      _description,
      _place,
      _online,
      _registration,
      _price,
      _capacity,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  DateTime _toInstant(DateTime value) {
    final hour = _allDay ? 0 : value.hour;
    final minute = _allDay ? 0 : value.minute;
    final zoned = tz.TZDateTime(
      eventZone(widget.timezone),
      value.year,
      value.month,
      value.day,
      hour,
      minute,
    );
    if (zoned.year != value.year ||
        zoned.month != value.month ||
        zoned.day != value.day ||
        zoned.hour != hour ||
        zoned.minute != minute) {
      throw const FormatException(
        'Такого местного времени нет из-за перевода часов.',
      );
    }
    return zoned.toUtc();
  }

  Future<void> _pickDate({required bool end}) async {
    final previous =
        (end ? _end : _start) ?? _start.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(previous.year, previous.month, previous.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (!mounted || date == null) return;
    final time = _allDay
        ? const TimeOfDay(hour: 0, minute: 0)
        : await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(previous),
          );
    if (!mounted || time == null) return;
    final picked = DateTime.utc(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (end) {
        _end = picked;
        _endEdited = true;
      } else {
        _start = picked;
        _startEdited = true;
      }
    });
  }

  Future<void> _selectCover() async {
    try {
      final cover = await selectImage();
      if (mounted && cover != null) {
        setState(() {
          _cover = cover;
          _removeCover = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  Future<void> _lookUp({required bool useLocation}) async {
    final text = _place.text.trim();
    if (!useLocation && text.length < 3) {
      setState(() => _placeFeedback = 'Для поиска укажите хотя бы 3 символа.');
      return;
    }
    final repository = ref.read(eventEditorProvider);
    setState(() {
      _lookingUpPlace = true;
      _resolvingMapAddress = false;
      _placeFeedback = null;
    });
    try {
      EventPlace place;
      if (useLocation) {
        final point = await currentLocation();
        try {
          place = await repository.resolvePlaceAt(
            latitude: point.latitude,
            longitude: point.longitude,
          );
        } on Exception {
          place = EventPlace(
            latitude: point.latitude,
            longitude: point.longitude,
          );
        }
      } else {
        final suggestions = await repository.suggest(text);
        if (!mounted) return;
        final selection = await showModalBottomSheet<PlaceSuggestion>(
          context: context,
          builder: (context) => SafeArea(
            child: suggestions.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Подсказок нет. Адрес можно ввести вручную.'),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final suggestion in suggestions)
                        ListTile(
                          title: Text(suggestion.title),
                          subtitle: Text(suggestion.subtitle),
                          onTap: () => Navigator.pop(context, suggestion),
                        ),
                    ],
                  ),
          ),
        );
        if (selection == null) return;
        place = await repository.resolvePlace(
          selection.address,
          uri: selection.uri,
        );
      }
      if (!mounted) return;
      setState(() {
        _pinnedPlace = null;
        _resolved = place;
        _place.text = place.label;
      });
    } catch (error) {
      if (mounted) setState(() => _placeFeedback = errorMessage(error));
    } finally {
      if (mounted) setState(() => _lookingUpPlace = false);
    }
  }

  String? _url(String? raw, {bool required = false}) {
    if (raw?.trim().isEmpty ?? true) return required ? 'Укажите ссылку.' : null;
    final uri = Uri.tryParse(raw!.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return 'Укажите ссылку с http:// или https://.';
    }
    return null;
  }

  Future<void> _save({required bool publish}) async {
    if (_busy || _lookingUpPlace) return;
    final format = _format;
    if (format == null) {
      setState(() => _error = 'Выберите формат события.');
      return;
    }
    if (!_form.currentState!.validate()) {
      setState(() => _error = 'Проверьте выделенные поля.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_offline && _resolvingMapAddress) await _mapAddressRequest;
      if (!mounted) return;
      final initial = widget.initial;
      final unchangedTimeMode = initial != null && initial.allDay == _allDay;
      final start = unchangedTimeMode && !_startEdited
          ? initial.startsAt
          : _toInstant(_start);
      final end = _end == null
          ? null
          : unchangedTimeMode && !_endEdited
          ? initial.endsAt
          : _toInstant(_end!);
      if (end != null && !end.isAfter(start)) {
        throw const FormatException('Окончание должно быть позже начала.');
      }
      final input = (
        title: _title.text.trim(),
        description: _description.text.trim(),
        tagIds: _tags.toList(),
        startsAt: start,
        endsAt: end,
        timezone: widget.timezone,
        allDay: _allDay,
        format: format,
        place: _offline
            ? _resolved ??
                  EventPlace(
                    address: _optional(_place),
                    latitude: _pinnedPlace?.latitude,
                    longitude: _pinnedPlace?.longitude,
                  )
            : null,
        onlineUrl: _usesOnline ? _optional(_online) : null,
        registrationUrl: _optional(_registration),
        price: _optional(_price)?.replaceAll(',', '.') ?? '0',
        capacity: int.tryParse(_capacity.text.trim()),
        visibility: _visibility,
        joinPolicy: _visibility == 'UNLISTED' ? 'OPEN' : _joinPolicy,
      );
      final event = await _flow.save(
        actorId: widget.actorId,
        input: input,
        publish: publish,
        cover: _cover,
        removeCover: _removeCover,
      );
      if (!mounted) return;
      refreshEventEditorData(ref, event.id, widget.actorId);
      final target = '/events/${event.id}';
      if (context.canPop()) {
        // Reopening details from an existing event would duplicate it on the stack.
        if (widget.initial != null) {
          context.pop();
        } else {
          context.pushReplacement(target);
        }
      } else {
        context.go(target);
      }
    } catch (error) {
      if (!mounted) return;
      final id = _flow.savedId;
      if (id != null) refreshEventEditorData(ref, id, widget.actorId);
      setState(
        () => _error = id != null && widget.initial == null
            ? 'Черновик сохранён. ${errorMessage(error)} Вы можете повторить действие.'
            : errorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _dateLabel(DateTime value) {
    final loc = MaterialLocalizations.of(context);
    final date = appCompactDate(value, today: _local(DateTime.now()));
    return _allDay
        ? date
        : '$date · ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(value), alwaysUse24HourFormat: true)}';
  }

  Widget _dateField(String label, DateTime? value, {required bool end}) =>
      AppFieldFrame(
        enabled: !_busy,
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            dense: true,
            enabled: !_busy,
            contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 0, 4, 0),
            horizontalTitleGap: 0,
            title: Text(label),
            subtitle: Text(value == null ? 'Не указано' : _dateLabel(value)),
            onTap: _busy ? null : () => _pickDate(end: end),
            trailing: end && value != null
                ? IconButton(
                    tooltip: 'Убрать окончание',
                    onPressed: _busy ? null : () => setState(() => _end = null),
                    icon: const Icon(Icons.close, size: 18),
                  )
                : null,
          ),
        ),
      );

  Widget _choice(
    String label,
    String selected,
    Map<String, String> values,
    ValueChanged<String> change,
  ) => AppDropdownField<String>(
    label: label,
    initialValue: selected,
    items: [
      for (final entry in values.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: _busy ? null : (value) => setState(() => change(value!)),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    String? Function(String?)? validate,
    int? maxLength,
    bool numeric = false,
    int lines = 1,
  }) => AppTextField(
    controller: controller,
    label: label,
    enabled: !_busy,
    validator: validate,
    maxLength: maxLength,
    maxLines: lines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
  );

  String? _validatePrice(String? value) {
    final text = value?.trim().replaceAll(',', '.') ?? '';
    if (text.isEmpty) return null;
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text) ||
        (num.tryParse(text) ?? -1) > 100000000) {
      return 'Укажите сумму с точностью до двух знаков.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: AppFieldFrame.spacing,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: EventHeroCover(
                coverUrl: _removeCover ? null : widget.initial?.coverUrl,
                localBytes: _cover?.bytes,
                actions: [
                  IconButton.filledTonal(
                    tooltip: 'Загрузить обложку',
                    onPressed: _busy ? null : _selectCover,
                    icon: const Icon(Icons.file_upload_outlined),
                  ),
                  if (_cover != null ||
                      (!_removeCover && widget.initial?.coverUrl != null))
                    IconButton.filledTonal(
                      tooltip: 'Убрать обложку',
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _cover = null;
                              _removeCover = true;
                            }),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                ],
              ),
            ),
            _field(
              'Название события',
              _title,
              maxLength: 200,
              validate: (value) =>
                  (value?.trim().isEmpty ?? true) ? 'Укажите название.' : null,
            ),
            _field('Описание', _description, lines: 4),
            AppSegmentedControl<String>(
              label: 'Формат',
              value: _format,
              options: _formats,
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      if (_format == null) _error = null;
                      _format = value;
                    }),
            ),
            if (_format == null)
              const Text('Выберите очный или онлайн-формат для сохранения.'),
            if (_offline) ...[
              AppTextField(
                controller: _place,
                enabled: !_busy && !_lookingUpPlace,
                label: 'Адрес или заведение',
                helperText: _resolvingMapAddress
                    ? 'Определяем адрес…'
                    : _resolved?.label.isEmpty == true ||
                          (_resolved == null && _pinnedPlace != null)
                    ? 'Точка на карте'
                    : null,
                inputFeedback: _placeFeedback,
                onChanged: (_) {
                  if (_resolved == null &&
                      _placeFeedback == null &&
                      !_resolvingMapAddress) {
                    return;
                  }
                  setState(() {
                    _resolved = null;
                    _resolvingMapAddress = false;
                    _placeFeedback = null;
                  });
                },
                validator: (value) {
                  if (_resolved != null) return null;
                  final text = value?.trim() ?? '';
                  if (text.isEmpty && _pinnedPlace == null) {
                    return 'Укажите адрес или выберите место.';
                  }
                  return text.length > 500
                      ? 'Адрес должен быть до 500 символов.'
                      : null;
                },
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: _busy || _lookingUpPlace
                        ? null
                        : () => _lookUp(useLocation: false),
                    child: const Text('Найти адрес'),
                  ),
                  TextButton(
                    onPressed: _busy || _lookingUpPlace
                        ? null
                        : () => _lookUp(useLocation: true),
                    child: const Text('Моё местоположение'),
                  ),
                ],
              ),
            ],
            if (_usesOnline)
              _field(
                'Ссылка на трансляцию',
                _online,
                validate: (v) => _url(v, required: true),
              ),
            _choice('Видимость', _visibility, const {
              'PUBLIC': 'Для всех',
              'FRIENDS': 'Для друзей',
              'UNLISTED': 'По приглашению',
            }, (v) => _visibility = v),
            if (_visibility == 'UNLISTED')
              const Text(
                'Участвовать можно по ссылке или по личному приглашению.',
              )
            else
              _choice('Участие', _joinPolicy, const {
                'OPEN': 'Открытое',
                'REQUEST': 'По заявке',
                'EXTERNAL': 'Внешняя регистрация',
              }, (v) => _joinPolicy = v),
            _field(
              'Ссылка на регистрацию',
              _registration,
              validate: (v) => _url(
                v,
                required:
                    _visibility != 'UNLISTED' && _joinPolicy == 'EXTERNAL',
              ),
            ),
            if (widget.initial != null)
              SwitchListTile(
                title: const Text('Весь день'),
                value: _allDay,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _allDay = value),
              ),
            IntrinsicHeight(
              child: Row(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _dateField('с', _start, end: false)),
                  Expanded(child: _dateField('до', _end, end: true)),
                ],
              ),
            ),
            _field(
              'Максимум участников',
              _capacity,
              numeric: true,
              validate: (value) {
                if (value?.trim().isEmpty ?? true) return null;
                return (int.tryParse(value!.trim()) ?? 0) < 1
                    ? 'Укажите целое число от 1.'
                    : null;
              },
            ),
            _field('Цена', _price, numeric: true, validate: _validatePrice),
            const Text('Тематики (до пяти)'),
            AsyncContent(
              value: ref.watch(eventTagCatalogProvider),
              retry: () => ref.invalidate(eventTagCatalogProvider),
              builder: (groups) => Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final group in groups)
                    if (group.tags.isNotEmpty)
                      Column(
                        spacing: 4,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (group.category case final category?)
                            EventTagCategoryLabel(category: category),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final tag in group.tags)
                                FilterChip(
                                  label: Text(tag.label),
                                  selected: _tags.contains(tag.id),
                                  showCheckmark: false,
                                  onSelected:
                                      _busy ||
                                          (!_tags.contains(tag.id) &&
                                              _tags.length >= 5)
                                      ? null
                                      : (selected) => setState(() {
                                          selected
                                              ? _tags.add(tag.id)
                                              : _tags.remove(tag.id);
                                        }),
                                ),
                            ],
                          ),
                        ],
                      ),
                ],
              ),
            ),
            if (_error case final error?) Text(error),
            if (_busy) const LinearProgressIndicator(),
            if (widget.initial == null ||
                widget.initial?.status == 'DRAFT') ...[
              FilledButton(
                onPressed: _busy || _lookingUpPlace
                    ? null
                    : () => _save(publish: true),
                child: const Text('Опубликовать'),
              ),
              OutlinedButton(
                onPressed: _busy || _lookingUpPlace
                    ? null
                    : () => _save(publish: false),
                child: const Text('Сохранить черновик'),
              ),
            ] else
              FilledButton(
                onPressed: _busy || _lookingUpPlace
                    ? null
                    : () => _save(publish: false),
                child: const Text('Сохранить изменения'),
              ),
          ],
        ),
      ),
    ),
  );
}
