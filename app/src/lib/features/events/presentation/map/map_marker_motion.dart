import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

import '../../domain/event_repository.dart';
import 'event_map_surface.dart';
import 'map_discovery_controller.dart';

const _rest = (
  poses: <String, MapMarkerPose>{},
  exiting: <String, ExitingMapMarker>{},
);

/// Shared transition between cluster levels. Only markers with a relative
/// in the previous or next level participate.
class MapMarkerMotion extends ValueNotifier<MapMarkerMotionFrame> {
  MapMarkerMotion(TickerProvider vsync) : super(_rest) {
    _animation = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 220),
    )..addListener(_tick);
  }

  late final AnimationController _animation;
  Map<String, ({MapMarkerPose from, MapMarkerPose to})> _paths = const {};
  Map<String, ExitingMapMarker> _exiting = const {};

  void transition(MapDiscoverySnapshot previous, MapDiscoverySnapshot next) {
    final oldLevel = previous.clusterLevel;
    final newLevel = next.clusterLevel;
    if (oldLevel == null || newLevel == null || oldLevel == newLevel) return;
    final oldPoses = value.poses;
    final oldMarkers = {
      for (final marker in previous.markers) marker.id: marker,
    };
    final newMarkers = {for (final marker in next.markers) marker.id: marker};
    final splitting = newLevel > oldLevel;
    final oldOwners = splitting ? _owners(previous) : const <String, String>{};
    final newOwners = splitting ? const <String, String>{} : _owners(next);
    final paths = <String, ({MapMarkerPose from, MapMarkerPose to})>{};
    final exits = <String, ExitingMapMarker>{};
    final parents = <String>{};

    if (splitting) {
      for (final marker in next.markers) {
        if (oldMarkers.containsKey(marker.id)) continue;
        final parent = _relative(next, marker, oldOwners, oldMarkers);
        if (parent == null || newMarkers.containsKey(parent.id)) continue;
        parents.add(parent.id);
        paths[marker.id] = (
          from:
              oldPoses[marker.id] ??
              _withOpacity(oldPoses[parent.id] ?? markerPose(parent), .18),
          to: markerPose(marker),
        );
      }
      for (final id in parents) {
        final marker = oldMarkers[id]!;
        final from = oldPoses[id] ?? markerPose(marker);
        exits[id] = (marker: marker, style: previous.styles[id]);
        paths[id] = (from: from, to: _withOpacity(from, 0));
      }
    } else {
      for (final marker in previous.markers) {
        if (newMarkers.containsKey(marker.id)) continue;
        final parent = _relative(previous, marker, newOwners, newMarkers);
        if (parent == null || oldMarkers.containsKey(parent.id)) continue;
        parents.add(parent.id);
        exits[marker.id] = (marker: marker, style: previous.styles[marker.id]);
        paths[marker.id] = (
          from: oldPoses[marker.id] ?? markerPose(marker),
          to: _withOpacity(markerPose(parent), 0),
        );
      }
      for (final id in parents) {
        final to = markerPose(newMarkers[id]!);
        paths[id] = (from: oldPoses[id] ?? _withOpacity(to, .18), to: to);
      }
    }

    if (paths.isEmpty) {
      clear();
      return;
    }
    _paths = paths;
    _exiting = Map.unmodifiable(exits);
    _animation.forward(from: 0);
  }

  static Map<String, String> _owners(MapDiscoverySnapshot snapshot) => {
    for (final group in snapshot.members.entries)
      for (final point in group.value) point.event.id: group.key,
  };

  static EventMarker? _relative(
    MapDiscoverySnapshot snapshot,
    EventMarker marker,
    Map<String, String> owners,
    Map<String, EventMarker> targets,
  ) {
    final members = snapshot.members[marker.id];
    if (members == null) return null;
    for (final point in members) {
      final target = targets[owners[point.event.id]];
      if (target != null) return target;
    }
    return null;
  }

  static MapMarkerPose _withOpacity(MapMarkerPose pose, double opacity) =>
      (latitude: pose.latitude, longitude: pose.longitude, opacity: opacity);

  void _tick() {
    final raw = _animation.value;
    if (raw >= 1) {
      clear();
      return;
    }
    final progress = Curves.easeOutCubic.transform(raw);
    value = (
      poses: {
        for (final entry in _paths.entries)
          entry.key: _interpolate(entry.value.from, entry.value.to, progress),
      },
      exiting: _exiting,
    );
  }

  static MapMarkerPose _interpolate(
    MapMarkerPose from,
    MapMarkerPose to,
    double progress,
  ) => (
    latitude: from.latitude + (to.latitude - from.latitude) * progress,
    longitude: normalizeLongitude(
      from.longitude +
          normalizeLongitude(to.longitude - from.longitude) * progress,
    ),
    opacity: from.opacity + (to.opacity - from.opacity) * progress,
  );

  void clear() {
    _animation.stop();
    _paths = const {};
    _exiting = const {};
    value = _rest;
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }
}
