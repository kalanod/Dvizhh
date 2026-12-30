import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

import '../../domain/event_repository.dart';
import 'event_map_surface.dart';
import 'map_discovery_controller.dart';

const _rest = MapMarkerMotionFrame();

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
  Map<String, MarkerPath> _paths = const {};
  Map<String, ExitingMapMarker> _exiting = const {};

  void transition(MapDiscoverySnapshot previous, MapDiscoverySnapshot next) {
    final oldLevel = previous.clusterLevel;
    final newLevel = next.clusterLevel;
    if (oldLevel == null || newLevel == null || oldLevel == newLevel) return;
    if (identical(previous.markers, next.markers)) return;
    final oldFrame = value;
    final oldMarkers = {
      for (final marker in previous.markers) marker.id: marker,
    };
    final newMarkers = {for (final marker in next.markers) marker.id: marker};
    final splitting = newLevel > oldLevel;
    final oldOwners = splitting
        ? _owners(previous, newMarkers)
        : const <String, String>{};
    final newOwners = splitting
        ? const <String, String>{}
        : _owners(next, oldMarkers);
    final paths = <String, MarkerPath>{};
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
              oldFrame.poseFor(marker.id) ??
              _withOpacity(
                oldFrame.poseFor(parent.id) ?? markerPose(parent),
                .18,
              ),
          to: markerPose(marker),
        );
      }
      for (final id in parents) {
        final marker = oldMarkers[id]!;
        final from = oldFrame.poseFor(id) ?? markerPose(marker);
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
          from: oldFrame.poseFor(marker.id) ?? markerPose(marker),
          to: _withOpacity(markerPose(parent), 0),
        );
      }
      for (final id in parents) {
        final to = markerPose(newMarkers[id]!);
        paths[id] = (
          from: oldFrame.poseFor(id) ?? _withOpacity(to, .18),
          to: to,
        );
      }
    }

    if (paths.isEmpty) {
      clear();
      return;
    }
    _paths = Map.unmodifiable(paths);
    _exiting = Map.unmodifiable(exits);
    _animation.forward(from: 0);
  }

  // Stable groups cannot be parents of a split or merge.
  static Map<String, String> _owners(
    MapDiscoverySnapshot snapshot,
    Map<String, EventMarker> retained,
  ) => {
    for (final group in snapshot.members.entries)
      if (!retained.containsKey(group.key))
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
    value = MapMarkerMotionFrame(
      paths: _paths,
      exiting: _exiting,
      progress: Curves.easeOutCubic.transform(raw),
    );
  }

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
