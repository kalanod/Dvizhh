import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import '../../../design_system/floating_list_panel.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import '../domain/event_repository.dart';
import 'discovery_options.dart';
import 'event_preferences.dart';
import 'event_providers.dart';
import 'map/event_map_list.dart';
import 'map/event_map_surface.dart';
import 'map/map_creation_pin.dart';
import 'map/map_discovery_controller.dart';
import 'map/map_edge_zoom.dart';
import 'map/map_edge_zoom_camera.dart';
import 'map/map_event_peek.dart';
import 'map/map_marker_hold_controller.dart';
import 'map/map_marker_motion.dart';
import 'map/map_point_providers.dart';
import 'map/map_user_location.dart';
import 'map/mapkit_provider.dart';

class EventMap extends ConsumerStatefulWidget {
  const EventMap({
    super.key,
    required this.panel,
    required this.toolbarBuilder,
  });

  final FloatingListPanelController panel;

  static const toolbarHeight = 52.0;
  final Widget Function(
    double dockingProgress,
    bool panelExpanded,
    ValueChanged<GeoPoint> onLocate,
    VoidCallback onSearch,
    VoidCallback onCollapsePanel,
  )
  toolbarBuilder;

  @override
  ConsumerState<EventMap> createState() => _EventMapState();
}

class _EventMapState extends ConsumerState<EventMap>
    with SingleTickerProviderStateMixin {
  final _cameraTarget = ValueNotifier<MapCameraTarget?>(null);
  late final _markerMotion = MapMarkerMotion(this);
  FloatingListPanelController get _panel => widget.panel;
  late final _initialCamera = _getInitialCamera();
  final _peekTargets = {
    for (final target in MapPeekTarget.values) target: GlobalKey(),
  };
  bool _updatingPreference = false;
  late final _hold = MapMarkerHoldController(
    activate: _activatePeekTarget,
    targetAt: _peekTargetAt,
    onPreviewChanged: _setHoldPanel,
    readCamera: _currentCamera,
    moveCamera: (target) => _cameraTarget.value = target,
    animate: () => !MediaQuery.disableAnimationsOf(context),
  )..addListener(_holdChanged);
  ({String markerId, Set<String> eventIds, MapViewport? selectionArea})?
  _filter;
  final _liveViewport = ValueNotifier<MapViewport?>(null);
  MapEdgeZoomCamera? _edgeZoom;
  MapOffsetFromCenter? _offsetFromCenter;
  final _discovery = MapDiscoveryController();
  MapViewport? _discoveryViewport;
  MapDiscoverySnapshot? _snapshot;
  MapFocus? _shownFocus;

  void _focusEvent(MapFocus focus) {
    _hold.interruptCamera();
    _clearFilter();
    _panel.collapse(context);
    _panel.scrollToStart();
    final point = focus.target;
    _cameraTarget.value = MapCameraTarget(
      (latitude: point.latitude, longitude: point.longitude),
      math.max(_currentCamera().zoom, 16.0),
      animated: !MediaQuery.disableAnimationsOf(context),
    );
  }

  ({MapSurfaceState surface, EventMapRenderer render, Widget widget})? _mapView;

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

  MapCameraTarget _currentCamera() {
    final viewport = _liveViewport.value;
    return viewport == null
        ? _initialCamera
        : MapCameraTarget((
            latitude: viewport.latitude,
            longitude: viewport.longitude,
          ), viewport.zoom);
  }

  void _startEdgeZoom() {
    final user = ref.read(mapUserLocationProvider)?.coordinates;
    final markers = _snapshot?.markers ?? const <EventMarker>[];
    _edgeZoom = MapEdgeZoomCamera(
      _currentCamera(),
      anchor: MapEdgeZoomCamera.nearestAnchor([
        ?user,
        for (final marker in markers)
          (latitude: marker.latitude, longitude: marker.longitude),
      ], _offsetFromCenter),
    );
  }

  void _zoomFromEdge(double delta) {
    final target = _edgeZoom?.move(delta);
    if (target != null) _cameraTarget.value = target;
  }

  void _finishEdgeZoom() {
    final zoom = _edgeZoom?.target.zoom;
    _edgeZoom = null;
    final viewport = _liveViewport.value;
    if (zoom != null &&
        viewport != null &&
        (viewport.zoom - zoom).abs() < .001) {
      _publishViewport(viewport);
    }
  }

  void _tapMap() {
    if (_hold.suppressesMapTap) return;
    _clearFilter();
    _panel.collapse(context);
  }

  void _publishViewport(MapViewport area) {
    if (_edgeZoom != null || !_hold.acceptSettledViewport(area)) return;
    _updateDiscovery(area);
    ref.read(discoveryOptionsProvider.notifier).move(area);
  }

  MapPeekTarget? _peekTargetAt(Offset point) {
    for (final target in MapPeekTarget.values) {
      final box = _peekTargets[target]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final local = box.globalToLocal(point);
      final hit = target == MapPeekTarget.card
          ? (Offset.zero & box.size).contains(local)
          : (box.size.center(Offset.zero) - local).distance <=
                box.size.shortestSide / 2;
      if (hit) return target;
    }
    return null;
  }

  void _activatePeekTarget(MapHoldPreview preview, MapPeekTarget target) {
    if (preview case HeldMapLocation(:final point)) {
      if (target == MapPeekTarget.card) {
        context.pushNamed(
          'createEvent',
          queryParameters: {
            'lat': point.latitude.toString(),
            'lng': point.longitude.toString(),
          },
        );
      }
      return;
    }
    final event = preview as HeldMapEvent;
    switch (target) {
      case MapPeekTarget.card:
        _openEvent(event.id);
      case MapPeekTarget.favorite:
        unawaited(_setPreference(event.id, EventPreference.favorite));
      case MapPeekTarget.dismiss:
        unawaited(_setPreference(event.id, EventPreference.dismissed));
    }
  }

  Future<void> _setPreference(
    String eventId,
    EventPreference preference,
  ) async {
    if (_updatingPreference) return;
    _updatingPreference = true;
    try {
      await updateEventPreference(context, ref, eventId, preference);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      _updatingPreference = false;
    }
  }

  void _setHoldPanel(bool held) {
    if (held) {
      _panel.collapseTemporarily(context);
    } else {
      unawaited(_panel.restoreTemporaryCollapse(context));
    }
  }

  void _holdChanged() => setState(() {});

  @override
  void dispose() {
    _hold.dispose();
    _liveViewport.dispose();
    _cameraTarget.dispose();
    _markerMotion.dispose();
    super.dispose();
  }

  void _filterByGroup(EventMarker group) {
    final points = _snapshot?.members[group.id];
    if (group.count < 2 || points == null || points.length < 2) return;
    _panel.scrollToStart();
    setState(
      () => _filter = (
        markerId: group.id,
        eventIds: {for (final point in points) point.event.id},
        selectionArea: _discoveryViewport,
      ),
    );
    _panel.showPreview(context);
  }

  void _clearFilter() {
    if (_filter == null) return;
    _panel.scrollToStart();
    setState(() => _filter = null);
  }

  void _cameraFrame(
    MapViewport viewport,
    MapOffsetFromCenter offsetFromCenter,
  ) {
    _offsetFromCenter = offsetFromCenter;
    if (viewport == _liveViewport.value) return;
    _liveViewport.value = viewport;
    if (!_hold.controlsCamera) _updateDiscovery(viewport);
  }

  void _updateDiscovery(MapViewport viewport) {
    final selectionArea = _filter?.selectionArea;
    if (selectionArea != null &&
        ((viewport.latitude - selectionArea.latitude).abs() > .00001 ||
            normalizeLongitude(viewport.longitude - selectionArea.longitude)
                    .abs() >
                .00001 ||
            (viewport.zoom - selectionArea.zoom).abs() > .001)) {
      _clearFilter();
    }
    _discoveryViewport = viewport;
    final options = ref.read(discoveryOptionsProvider);
    final next = _discovery.snapshot(
      viewport: viewport,
      query: mapPointQuery(options),
      cache: ref.read(mapPointCacheProvider),
      selectedEventIds: _filter?.eventIds,
    );
    final previous = _snapshot;
    if (previous != null && !MediaQuery.disableAnimationsOf(context)) {
      _markerMotion.transition(previous, next);
    }
    if (next != _snapshot) setState(() => _snapshot = next);

    ref
        .read(mapCellDemandProvider.notifier)
        .move(viewport, _discovery.windowFor(viewport));
  }

  void _expandForSearch() => _panel.showFull(context);

  void _collapsePanel() => _panel.collapse(context);

  void _openEvent(String id) =>
      context.pushNamed('event', pathParameters: {'id': id});

  void _centerOnUser(GeoPoint position) {
    _hold.interruptCamera();
    ref.read(discoveryOptionsProvider.notifier).setOrigin(position);
    _cameraTarget.value = MapCameraTarget(position, 13);
  }

  void _tapMarker(EventMarker marker) {
    if (_hold.suppressesMapTap) return;
    if (marker.eventId case final id?) {
      _openEvent(id);
    } else {
      _filterByGroup(marker);
    }
  }

  void _holdMarker(EventMarker marker) {
    final event = _snapshot?.members[marker.id]?.first.event;
    final id = event?.id ?? marker.eventId;
    if (id == null) return;
    _hold.start(
      HeldMapEvent(
        id: id,
        title: event?.title ?? marker.title ?? 'Событие',
        event: event,
      ),
      (latitude: marker.latitude, longitude: marker.longitude),
    );
  }

  void _holdListEvent(Event event) {
    final place = event.place;
    final latitude = place?.latitude;
    final longitude = place?.longitude;
    if (latitude == null || longitude == null) return;
    _hold.start(HeldMapEvent(id: event.id, title: event.title, event: event), (
      latitude: latitude,
      longitude: longitude,
    ));
  }

  void _holdMapPoint(GeoPoint point) =>
      _hold.start(HeldMapLocation(point), point);

  Widget _mapWidget(MapSurfaceState surface, EventMapRenderer render) {
    final previous = _mapView;
    if (previous != null &&
        previous.surface == surface &&
        previous.render == render) {
      return previous.widget;
    }
    final widget = MapUserLocationScope(
      builder: (userLocation) =>
          render(surface: surface, userLocation: userLocation),
    );
    _mapView = (surface: surface, render: render, widget: widget);
    return widget;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(eventFeedProvider);
    final options = ref.watch(discoveryOptionsProvider);
    final feed = ref.read(eventFeedProvider.notifier);
    final renderer = ref.watch(eventMapRendererProvider);
    final ready = renderer.asData != null;
    final focus = options.focus;
    if (ready && focus != _shownFocus) {
      _shownFocus = focus;
      if (focus != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _shownFocus == focus) _focusEvent(focus);
        });
      }
    }
    final preview = _hold.preview;
    final cache = ref.watch(mapPointCacheProvider);
    ref.watch(mapPointUpdatesProvider);
    final snapshot = _snapshot = _discovery.snapshot(
      viewport: _discoveryViewport ?? options.viewport,
      query: mapPointQuery(options),
      cache: cache,
      selectedEventIds: _filter?.eventIds,
    );

    final safePadding = MediaQuery.paddingOf(context);
    final top = safePadding.top + 8;

    ref.listen(discoveryOptionsProvider.select((value) => value.query), (_, _) {
      _hold.cancel();
      _markerMotion.clear();
      _panel.scrollToStart();
    });
    ref.listen(sessionProvider.select((session) => session.value?.id), (_, _) {
      _hold.cancel();
      _markerMotion.clear();
      _clearFilter();
    });
    final MapSurfaceState surface = (
      initialCamera: _initialCamera,
      cameraTarget: _cameraTarget,
      markers: snapshot.markers,
      markerStyles: snapshot.styles,
      markerMotion: _markerMotion,
      selectedMarkerId: _filter?.markerId,
      onViewport: _publishViewport,
      onCameraFrame: _cameraFrame,
      holdingPreview: preview != null,
      onMarkerHold: _holdMarker,
      onMapHold: _holdMapPoint,
      onMarkerTap: _tapMarker,
      onMapTap: _tapMap,
    );

    return Listener(
      onPointerDown: _hold.pointerDown,
      onPointerMove: _hold.pointerMove,
      onPointerUp: _hold.pointerUp,
      onPointerCancel: _hold.pointerCancel,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AsyncContent(
            value: renderer,
            retry: () => ref.invalidate(eventMapRendererProvider),
            builder: (render) => TabSwipeBoundary(
              child: RepaintBoundary(child: _mapWidget(surface, render)),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, -.015),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: switch (preview) {
                  HeldMapLocation(:final point) => MapCreationPin(
                    key: ValueKey(point),
                    point: point,
                    cameraFrames: _liveViewport,
                    project: (point) => _offsetFromCenter?.call(point),
                  ),
                  _ => null,
                },
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !ready || preview != null,
              child: TabSwipeBoundary(
                child: MapEdgeZoom(
                  rightBottomInset: safePadding.bottom + (ready ? 36 : 0),
                  onStart: _startEdgeZoom,
                  onDelta: _zoomFromEdge,
                  onEnd: _finishEdgeZoom,
                  onTap: _tapMap,
                ),
              ),
            ),
          ),
          Positioned(
            top: top,
            left: 0,
            right: 0,
            height: EventMap.toolbarHeight,
            child: AnimatedBuilder(
              animation: _panel.layoutChanges,
              builder: (context, _) {
                final progress = _panel.dockingProgress;
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12 * (1 - progress),
                  ),
                  child: TabSwipeBoundary(
                    child: focus == null
                        ? widget.toolbarBuilder(
                            progress,
                            _panel.isExpanded,
                            _centerOnUser,
                            _expandForSearch,
                            _collapsePanel,
                          )
                        : PopScope<void>(
                            canPop: false,
                            onPopInvokedWithResult: (didPop, _) {
                              if (didPop) return;
                              if (_panel.isExpanded) {
                                _collapsePanel();
                              } else {
                                ref
                                    .read(discoveryOptionsProvider.notifier)
                                    .focus(null);
                              }
                            },
                            child: Material(
                              color: Theme.of(context).colorScheme.surface,
                              elevation: 3,
                              borderRadius: BorderRadius.circular(
                                26 * (1 - progress),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextButton.icon(
                                      onPressed: () => _focusEvent(focus),
                                      icon: const Icon(
                                        Icons.location_on_outlined,
                                      ),
                                      label: Text(
                                        focus.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Вернуть обычную карту',
                                    onPressed: () => ref
                                        .read(discoveryOptionsProvider.notifier)
                                        .focus(null),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                );
              },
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
                  trailing: TabSwipeBoundary(
                    child: IconButton(
                      tooltip: 'Повторить поиск событий',
                      onPressed: feed.reload,
                      icon: const Icon(Icons.refresh),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            key: const ValueKey('event-list-panel'),
            top: top + EventMap.toolbarHeight,
            bottom: math.max(
              safePadding.bottom,
              MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: FloatingListPanel(
              controller: _panel,
              title: 'Движи рядом',
              previewBodyHeight: 2.5 * EventMapList.rowHeightOf(context),
              restingBottomInset: ready ? 40 : 12,
              filter: _filter == null
                  ? null
                  : IconButton(
                      tooltip: 'Все события в области',
                      onPressed: _clearFilter,
                      icon: Badge(
                        isLabelVisible: _filter!.eventIds.length > 1,
                        label: Text('${_filter!.eventIds.length}'),
                        child: const Icon(Icons.filter_list_off),
                      ),
                    ),
              slivers: [
                EventMapList(
                  entries: snapshot.rows,
                  panel: _panel,
                  onEvent: (event) => _openEvent(event.id),
                  onHold: _holdListEvent,
                  onRetry: feed.reload,
                  error: state.hasError ? state.error : null,
                  loading: ready && !state.hasError && !snapshot.covered,
                ),
              ],
            ),
          ),
          if (preview != null)
            Positioned.fill(
              child: MapEventPeek(
                preview: preview,
                targetKeys: _peekTargets,
                hovered: _hold.hovered,
                toolbarBottom: top + 50,
              ),
            ),
        ],
      ),
    );
  }
}
