import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../domain/event.dart';
import '../../domain/event_repository.dart';
import '../discovery_options.dart';
import 'event_map_surface.dart';

enum MapPeekTarget { card, favorite, dismiss }

sealed class MapHoldPreview {
  const MapHoldPreview();
}

class HeldMapEvent extends MapHoldPreview {
  const HeldMapEvent({required this.id, required this.title, this.event});

  final String id;
  final String title;
  final Event? event;
}

class HeldMapLocation extends MapHoldPreview {
  const HeldMapLocation(this.point);

  final GeoPoint point;
}

class MapMarkerHoldController extends ChangeNotifier {
  MapMarkerHoldController({
    required this.activate,
    required this.targetAt,
    required this.onPreviewChanged,
    required this.readCamera,
    required this.moveCamera,
    required this.animate,
  });

  static const _previewZoom = 16.0;

  final void Function(MapHoldPreview, MapPeekTarget) activate;
  final MapCameraTarget Function() readCamera;
  final ValueChanged<MapCameraTarget> moveCamera;
  final bool Function() animate;
  final MapPeekTarget? Function(Offset) targetAt;
  final ValueChanged<bool> onPreviewChanged;

  final _pointers = <int>{};
  Offset? _position;
  Offset? _holdPosition;
  MapHoldPreview? _preview;
  MapCameraTarget? _originalCamera;
  MapCameraTarget? _returnTarget;
  bool _dragged = false;
  MapPeekTarget? _hovered;
  DateTime? _suppressTapUntil;

  MapHoldPreview? get preview => _preview;
  MapPeekTarget? get hovered => _hovered;
  bool get controlsCamera => _preview != null || _returnTarget != null;
  bool get suppressesMapTap =>
      _preview != null || (_suppressTapUntil?.isAfter(DateTime.now()) ?? false);

  void pointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == 1) {
      _returnTarget = null;
      _suppressTapUntil = null;
      _position = event.position;
    } else {
      cancel();
    }
  }

  void pointerMove(PointerMoveEvent event) {
    if (_pointers.length != 1 || !_pointers.contains(event.pointer)) return;
    _position = event.position;
    final origin = _holdPosition;
    if (origin == null) return;
    if ((event.position - origin).distance > 8) _dragged = true;
    final hovered = _dragged ? targetAt(event.position) : null;
    if (_hovered == hovered) return;
    _hovered = hovered;
    notifyListeners();
  }

  void pointerUp(PointerUpEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    final selected = _preview;
    final target = selected != null && _dragged
        ? targetAt(event.position)
        : null;
    _position = null;
    _finish(openingEvent: target == MapPeekTarget.card);
    if (selected != null && target != null) activate(selected, target);
  }

  void pointerCancel(PointerCancelEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    _position = null;
    cancel();
  }

  void start(MapHoldPreview preview, GeoPoint center) {
    if (_preview != null || _pointers.length != 1 || _position == null) return;
    final original = _originalCamera = readCamera();
    _returnTarget = null;
    _holdPosition = _position;
    _preview = preview;
    onPreviewChanged(true);
    notifyListeners();
    moveCamera(
      MapCameraTarget(
        center,
        math.max(original.zoom, _previewZoom),
        animated: animate(),
      ),
    );
  }

  void cancel() => _finish();

  void interruptCamera() {
    _returnTarget = null;
    _finish(restoreCamera: false);
  }

  void _finish({bool openingEvent = false, bool restoreCamera = true}) {
    final original = _originalCamera;
    if (original == null) return;
    _originalCamera = null;
    _preview = null;
    if (restoreCamera) {
      _returnTarget = MapCameraTarget(
        original.center,
        original.zoom,
        animated: !openingEvent && animate(),
      );
    }
    _suppressTapUntil = DateTime.now().add(const Duration(milliseconds: 400));
    _holdPosition = null;
    _hovered = null;
    _dragged = false;
    onPreviewChanged(false);
    notifyListeners();
    final target = _returnTarget;
    if (target != null) moveCamera(target);
  }

  bool acceptSettledViewport(MapViewport area) {
    if (_preview != null) return false;
    final target = _returnTarget;
    if (target == null) return true;
    if ((area.zoom - target.zoom).abs() > .015 ||
        (area.latitude - target.center.latitude).abs() > .0001 ||
        normalizeLongitude(area.longitude - target.center.longitude).abs() >
            .0001) {
      return false;
    }
    _returnTarget = null;
    return true;
  }
}
