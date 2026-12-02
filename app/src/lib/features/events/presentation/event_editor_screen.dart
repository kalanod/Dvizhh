import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/media/media_upload.dart';
import '../../../core/platform/device_location.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import '../domain/event_editor.dart';
import 'event_card.dart';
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
  const EventEditorScreen({super.key, this.id});
  final String? id;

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
  });
  final String actorId, timezone;
  final Event? initial;

  @override
  ConsumerState<_EditorForm> createState() => _EditorFormState();
}

class _EditorFormState extends ConsumerState<_EditorForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _description = TextEditingController(
    text: widget.initial?.description,
  );
  late final _place = TextEditingController(text: widget.initial?.place?.label);
  late final _online = TextEditingController(text: widget.initial?.onlineUrl);
  late final _registration = TextEditingController(
    text: widget.initial?.registrationUrl,
  );
  late final _price = TextEditingController(text: widget.initial?.priceMin);
  late final _priceMax = TextEditingController(text: widget.initial?.priceMax);
  late final _currency = TextEditingController(
    text: widget.initial?.currency ?? 'RUB',
  );
  late final _capacity = TextEditingController(
    text: widget.initial?.capacity?.toString(),
  );
  late final _tags =
      widget.initial?.tags.map((tag) => tag.id).toSet() ?? <String>{};
  late EventPlace? _resolved = widget.initial?.place;
  late DateTime _start = _local(
    widget.initial?.startsAt ?? DateTime.now().add(const Duration(days: 1)),
  );
  late DateTime? _end = widget.initial?.endsAt == null
      ? null
      : _local(widget.initial!.endsAt!);
  late bool _allDay = widget.initial?.allDay ?? false;
  late String _format = widget.initial?.format ?? 'OFFLINE';
  late String _visibility = widget.initial?.visibility ?? 'PUBLIC';
  late String _joinPolicy = widget.initial?.joinPolicy ?? 'OPEN';
  late final _flow = EventSaveFlow(
    ref.read(eventEditorProvider),
    ref.read(mediaUploadProvider),
    widget.initial,
  );
  bool _busy = false;
  bool _lookingUpPlace = false;
  String? _placeFeedback;
  String? _error;
  SelectedImage? _cover;
  bool _removeCover = false;
  bool _startEdited = false;
  bool _endEdited = false;

  DateTime _local(DateTime value) => eventLocalTime(value, widget.timezone);
  String? _optional(TextEditingController field) =>
      field.text.trim().isEmpty ? null : field.text.trim();
  bool get _offline => _format != 'ONLINE';
  bool get _usesOnline => _format != 'OFFLINE';

  @override
  void dispose() {
    for (final controller in [
      _title,
      _description,
      _place,
      _online,
      _registration,
      _price,
      _priceMax,
      _currency,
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
      _placeFeedback = null;
    });
    try {
      final EventPlace place;
      if (useLocation) {
        final point = await currentLocation();
        EventPlace? address;
        try {
          address = await repository.resolvePlace(
            '${point.longitude},${point.latitude}',
          );
        } catch (_) {
          // A valid location remains usable when reverse geocoding is offline.
        }
        place = EventPlace(
          name: address?.name,
          city: address?.city,
          address: address?.address,
          latitude: point.latitude,
          longitude: point.longitude,
        );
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
        _resolved = place;
        _place.text = place.label.isNotEmpty
            ? place.label
            : '${place.latitude?.toStringAsFixed(5)}, ${place.longitude?.toStringAsFixed(5)}';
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

  String? _priceValue(TextEditingController controller) =>
      _optional(controller)?.replaceAll(',', '.');

  Future<void> _save({required bool publish}) async {
    if (_busy || _lookingUpPlace) return;
    if (!_form.currentState!.validate()) {
      setState(() => _error = 'Проверьте выделенные поля.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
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
        format: _format,
        place: _offline
            ? _resolved ?? EventPlace(address: _place.text.trim())
            : null,
        onlineUrl: _usesOnline ? _optional(_online) : null,
        registrationUrl: _optional(_registration),
        priceMin: _priceValue(_price),
        priceMax: _priceValue(_priceMax),
        currency: _currency.text.trim().toUpperCase(),
        capacity: int.tryParse(_capacity.text.trim()),
        visibility: _visibility,
        joinPolicy: _joinPolicy,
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
    final date = loc.formatMediumDate(value);
    return _allDay
        ? date
        : '$date · ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(value), alwaysUse24HourFormat: true)}';
  }

  Widget _choice(
    String label,
    String selected,
    Map<String, String> values,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
              options: const {
                'OFFLINE': 'Очное',
                'ONLINE': 'Онлайн',
                'HYBRID': 'Гибридное',
              },
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _format = value),
            ),
            const SizedBox(height: 12),
            if (_offline) ...[
              AppTextField(
                controller: _place,
                enabled: !_busy && !_lookingUpPlace,
                label: 'Адрес или заведение',
                inputFeedback: _placeFeedback,
                onChanged: (_) {
                  _resolved = null;
                  if (_placeFeedback != null) {
                    setState(() => _placeFeedback = null);
                  }
                },
                validator: (value) {
                  if (_resolved != null) return null;
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Укажите адрес или выберите место.';
                  return text.length > 500
                      ? 'Адрес должен быть до 500 символов.'
                      : null;
                },
              ),
              Wrap(
                spacing: 8,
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
              'UNLISTED': 'По ссылке',
              'PRIVATE': 'Только приглашённые',
            }, (v) => _visibility = v),
            _choice('Участие', _joinPolicy, const {
              'OPEN': 'Открытое',
              'REQUEST': 'По заявке',
              'INVITE_ONLY': 'По приглашению',
              'EXTERNAL': 'Внешняя регистрация',
            }, (v) => _joinPolicy = v),
            _field(
              'Ссылка на регистрацию',
              _registration,
              validate: (v) => _url(v, required: _joinPolicy == 'EXTERNAL'),
            ),
            SwitchListTile(
              title: const Text('Весь день'),
              value: _allDay,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _allDay = value),
            ),
            Text('Часовой пояс: ${widget.timezone}'),
            ListTile(
              title: const Text('Начало'),
              subtitle: Text(_dateLabel(_start)),
              onTap: _busy ? null : () => _pickDate(end: false),
            ),
            ListTile(
              title: const Text('Окончание'),
              subtitle: Text(_end == null ? 'Не указано' : _dateLabel(_end!)),
              onTap: _busy ? null : () => _pickDate(end: true),
              trailing: _end == null
                  ? null
                  : IconButton(
                      tooltip: 'Убрать окончание',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _end = null),
                      icon: const Icon(Icons.close),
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
            _field('Цена от', _price, numeric: true, validate: _validatePrice),
            _field(
              'Цена до',
              _priceMax,
              numeric: true,
              validate: (value) {
                final error = _validatePrice(value);
                final upper = num.tryParse(_priceValue(_priceMax) ?? '');
                final lower = num.tryParse(_priceValue(_price) ?? '') ?? 0;
                return error ??
                    (upper != null && (lower == 0 || upper < lower)
                        ? 'Проверьте диапазон цен.'
                        : null);
              },
            ),
            _field(
              'Валюта',
              _currency,
              maxLength: 3,
              validate: (value) =>
                  RegExp(r'^[A-Z]{3}$')
                      .hasMatch((value ?? '').trim().toUpperCase())
                  ? null
                  : 'Укажите код из трёх букв.',
            ),
            const SizedBox(height: 12),
            const Text('Тематики (до пяти)'),
            AsyncContent(
              value: ref.watch(eventTagsProvider),
              retry: () => ref.invalidate(eventTagsProvider),
              builder: (tags) => Wrap(
                spacing: 8,
                children: [
                  for (final tag in tags)
                    FilterChip(
                      label: Text(tag.label),
                      selected: _tags.contains(tag.id),
                      onSelected:
                          _busy ||
                              (!_tags.contains(tag.id) && _tags.length >= 5)
                          ? null
                          : (selected) => setState(() {
                              selected
                                  ? _tags.add(tag.id)
                                  : _tags.remove(tag.id);
                            }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_cover case final file?)
              Image.memory(
                file.bytes,
                height: 140,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Text('Не удалось показать файл.'),
              )
            else if (!_removeCover && widget.initial?.coverUrl != null)
              EventCover(url: widget.initial!.coverUrl!, height: 140),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _busy ? null : _selectCover,
                  child: const Text('Выбрать обложку'),
                ),
                if (_cover != null ||
                    (!_removeCover && widget.initial?.coverUrl != null))
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _cover = null;
                            _removeCover = true;
                          }),
                    child: const Text('Убрать обложку'),
                  ),
              ],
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
