import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/app_config.dart';
import 'event_map_surface.dart';

class RasterEventMap extends StatefulWidget {
  const RasterEventMap({
    super.key,
    required this.surface,
    required this.config,
  });

  final MapSurfaceState surface;
  final AppConfig config;

  @override
  State<RasterEventMap> createState() => _RasterEventMapState();
}

class _RasterEventMapState extends State<RasterEventMap> {
  final _map = MapController();
  Timer? _settle;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    widget.surface.cameraTarget.addListener(_move);
  }

  @override
  void dispose() {
    widget.surface.cameraTarget.removeListener(_move);
    _settle?.cancel();
    _map.dispose();
    super.dispose();
  }

  void _reportViewport() {
    if (!mounted || !_ready) return;
    final camera = _map.camera;
    final bounds = camera.visibleBounds;
    widget.surface.onViewport((
      west: normalizeLongitude(bounds.west),
      east: normalizeLongitude(bounds.east),
      south: bounds.south.clamp(-90.0, 90.0),
      north: bounds.north.clamp(-90.0, 90.0),
      latitude: camera.center.latitude,
      longitude: normalizeLongitude(camera.center.longitude),
      zoom: camera.zoom,
    ));
  }

  void _move() {
    final target = widget.surface.cameraTarget.value;
    if (!_ready || target == null) return;
    final bounds = target.bounds;
    if (bounds != null &&
        bounds.west < bounds.east &&
        bounds.south < bounds.north) {
      final fit = CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(bounds.south, bounds.west),
          LatLng(bounds.north, bounds.east),
        ),
        padding: const EdgeInsets.all(64),
        maxZoom: maxEventMapZoom,
        minZoom: target.zoom,
      );
      _map.fitCamera(fit);
    } else {
      _map.move(
        LatLng(target.center.latitude, target.center.longitude),
        target.zoom,
      );
    }
    _reportViewport();
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.surface;
    final config = widget.config;
    final scheme = Theme.of(context).colorScheme;
    final initial = surface.initialCamera;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: LatLng(
          initial.center.latitude,
          initial.center.longitude,
        ),
        initialZoom: initial.zoom,
        minZoom: 3,
        maxZoom: maxEventMapZoom,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, _) => surface.onMapTap(),
        onMapReady: () {
          _ready = true;
          if (surface.cameraTarget.value == null) {
            _reportViewport();
          } else {
            _move();
          }
        },
        onPositionChanged: (_, _) {
          _settle?.cancel();
          _settle = Timer(const Duration(milliseconds: 350), _reportViewport);
        },
      ),
      children: [
        if (config.tileUrl.isNotEmpty)
          TileLayer(
            urlTemplate: config.tileUrl,
            userAgentPackageName: 'app.dvizzh.dvizzh_app',
            panBuffer: 0,
          ),
        MarkerLayer(
          markers: [
            for (final marker in surface.markers)
              Marker(
                point: LatLng(marker.latitude, marker.longitude),
                width: 52,
                height: 52,
                child: IconButton.filled(
                  tooltip: marker.title ?? '${marker.count} событий',
                  style: IconButton.styleFrom(
                    backgroundColor: marker.id == surface.selectedMarkerId
                        ? scheme.tertiary
                        : scheme.primary,
                    foregroundColor: marker.id == surface.selectedMarkerId
                        ? scheme.onTertiary
                        : scheme.onPrimary,
                    side: BorderSide(color: scheme.surface, width: 2),
                  ),
                  onPressed: () => surface.onMarkerTap(marker),
                  icon: marker.eventId == null
                      ? Text(clusterCount(marker.count))
                      : const Icon(Icons.place_rounded),
                ),
              ),
          ],
        ),
        if (config.tileUrl.isNotEmpty && config.tileAttribution.isNotEmpty)
          SimpleAttributionWidget(
            source: Text(config.tileAttribution),
            onTap: config.tileAttributionUrl.isEmpty
                ? null
                : () {
                    final url = Uri.tryParse(config.tileAttributionUrl);
                    if (url != null &&
                        url.scheme == 'https' &&
                        url.host.isNotEmpty) {
                      unawaited(
                        launchUrl(url, mode: LaunchMode.externalApplication),
                      );
                    }
                  },
          ),
      ],
    );
  }
}
