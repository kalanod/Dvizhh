import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/floating_list_panel.dart';
import '../domain/event.dart';
import '../domain/event_repository.dart';
import 'discovery_options.dart';
import 'event_providers.dart';
import 'map/event_map_list.dart';
import 'map/event_map_preview.dart';
import 'map/event_map_surface.dart';
import 'map/mapkit_provider.dart';
import 'map/raster_event_map.dart';
import 'map/yandex_event_map.dart';

class EventMap extends ConsumerStatefulWidget {
  const EventMap({super.key, required this.toolbar});

  final Widget toolbar;

  @override
  ConsumerState<EventMap> createState() => _EventMapState();
}

class _EventMapState extends ConsumerState<EventMap> {
  final _cameraTarget = ValueNotifier<MapCameraTarget?>(null);
  final _panel = DraggableScrollableController();
  late final _initialCamera = _getInitialCamera();
  ({String id, String title, Event? event})? _selected;
  EventMarker? _cluster;
  bool _allEvents = false;

  MapCameraTarget _getInitialCamera() {
    final options = ref.read(discoveryOptionsProvider);
    final viewport = options.viewport;
    if (viewport != null) {
      return MapCameraTarget((
        latitude: viewport.latitude,
        longitude: viewport.longitude,
      ), viewport.zoom);
    }
    return MapCameraTarget(
      options.origin ?? defaultMapCenter,
      options.origin == null ? 12 : 13,
    );
  }

  @override
  void dispose() {
    _cameraTarget.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _revealPanel(double extent) {
    if (_panel.isAttached && _panel.size < extent) {
      FloatingListPanel.moveTo(context, _panel, extent);
    }
  }

  void _showEvent(String id, String title, {Event? event}) {
    setState(() => _selected = (id: id, title: title, event: event));
    _revealPanel(.58);
  }

  void _markerTapped(EventMarker marker) {
    if (marker.eventId case final id?) {
      _showEvent(id, marker.title ?? 'Событие');
    } else if (marker.selectionToken case final token?) {
      setState(() {
        _cluster = marker;
        _selected = null;
        _allEvents = false;
      });
      ref.read(discoveryOptionsProvider.notifier).selectCluster(token);
      _revealPanel(FloatingListPanel.previewExtent);
    } else {
      _dismissMapSelection();
      final zoom =
          ref.read(discoveryOptionsProvider).viewport?.zoom ??
          _initialCamera.zoom;
      _cameraTarget.value = MapCameraTarget(
        (latitude: marker.latitude, longitude: marker.longitude),
        (zoom + 1.5).clamp(3, maxEventMapZoom),
        bounds: marker.bounds,
      );
    }
  }

  void _clearEvent() {
    if (_selected != null) setState(() => _selected = null);
  }

  void _dismissMapSelection() {
    if (_selected != null) {
      _clearEvent();
    } else {
      ref.read(discoveryOptionsProvider.notifier).clearCluster();
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(eventFeedProvider);
    final markers = state.value?.page.markers ?? const <EventMarker>[];
    final options = ref.watch(discoveryOptionsProvider);
    final controller = ref.read(discoveryOptionsProvider.notifier);
    final listProvider = _allEvents ? allEventFeedProvider : eventFeedProvider;
    final list = _allEvents ? ref.watch(allEventFeedProvider) : state;
    final feed = ref.read(listProvider.notifier);
    final useMapKit = ref.watch(mapKitAvailableProvider);
    final mapKit = useMapKit ? ref.watch(mapKitInitializationProvider) : null;
    final ready = mapKit?.asData != null;
    final fallback = !useMapKit || mapKit?.hasError == true;
    final selected = _selected;
    final group = options.selectionToken == null ? null : _cluster;
    final top = MediaQuery.paddingOf(context).top + 8;
    final hasAttribution =
        ready ||
        (fallback &&
            config.tileUrl.isNotEmpty &&
            config.tileAttribution.isNotEmpty);

    ref.listen(discoveryOptionsProvider.select((value) => value.origin), (
      _,
      next,
    ) {
      if (next != null) _cameraTarget.value = MapCameraTarget(next, 13);
    });
    ref.listen(discoveryOptionsProvider.select((value) => value.query), (_, _) {
      _clearEvent();
    });
    ref.listen(
      discoveryOptionsProvider.select((value) => value.selectionToken),
      (previous, next) {
        if (previous != null && next == null && mounted) {
          setState(() {
            _cluster = null;
            _selected = null;
          });
        }
      },
    );

    String? selectedMarkerId = group?.id;
    if (selected != null) {
      for (final marker in markers) {
        if (marker.eventId == selected.id) {
          selectedMarkerId = marker.id;
          break;
        }
      }
    }
    final MapSurfaceState surface = (
      initialCamera: _initialCamera,
      cameraTarget: _cameraTarget,
      markers: markers,
      selectedMarkerId: selectedMarkerId,
      onViewport: controller.move,
      onMarkerTap: _markerTapped,
      onMapTap: _dismissMapSelection,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (ready)
          YandexEventMap(surface: surface)
        else if (fallback)
          RasterEventMap(surface: surface, config: config)
        else
          const Center(child: CircularProgressIndicator()),
        Positioned(top: top, left: 12, right: 12, child: widget.toolbar),
        if (mapKit?.hasError == true || (fallback && config.tileUrl.isEmpty))
          Positioned(
            top: top + 55,
            left: 12,
            child: IgnorePointer(
              child: Chip(
                avatar: const Icon(Icons.info_outline, size: 18),
                label: Text(
                  config.tileUrl.isEmpty
                      ? 'Подложка карты недоступна'
                      : 'Яндекс Карты недоступны',
                ),
              ),
            ),
          ),
        Positioned(
          top: top + 72,
          left: 0,
          right: 0,
          bottom: hasAttribution ? 40 : 12,
          child: FloatingListPanel(
            controller: _panel,
            title: selected != null
                ? 'Событие'
                : group != null
                ? 'Группа · ${group.count}'
                : 'События на карте',
            slivers: [
              if (selected != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  sliver: SliverToBoxAdapter(
                    child: EventMapPreview(
                      key: ValueKey(selected.id),
                      eventId: selected.id,
                      title: selected.title,
                      initialEvent: selected.event,
                      onClose: _clearEvent,
                    ),
                  ),
                )
              else ...[
                if (group == null)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                    sliver: SliverToBoxAdapter(
                      child: AppSegmentedControl<bool>(
                        options: const {false: 'На карте', true: 'Все события'},
                        value: _allEvents,
                        onChanged: (value) =>
                            setState(() => _allEvents = value),
                      ),
                    ),
                  ),
                EventMapList(
                  state: list.asData?.value,
                  groups: group == null && !_allEvents
                      ? markers
                            .where((marker) => marker.eventId == null)
                            .toList()
                      : const [],
                  onGroup: _markerTapped,
                  onEvent: (event) =>
                      _showEvent(event.id, event.title, event: event),
                  onMore: feed.more,
                  onRetry: feed.reload,
                  onCloseGroup: group != null ? controller.clearCluster : null,
                  error: list.hasError ? list.error : null,
                  loading: list.isLoading,
                  emptyMessage: _allEvents
                      ? 'По этим фильтрам событий нет'
                      : 'В этой области нет событий',
                ),
              ],
            ],
          ),
        ),
        if (state.hasError)
          Positioned(
            top: top + 58,
            left: 12,
            right: 12,
            child: Card(
              child: ListTile(
                title: Text(errorMessage(state.error!)),
                trailing: IconButton(
                  tooltip: 'Повторить поиск событий',
                  onPressed: ref.read(eventFeedProvider.notifier).reload,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
