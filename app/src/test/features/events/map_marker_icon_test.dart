import 'dart:ui' show ImageByteFormat;

import 'package:dvizzh_app/features/events/domain/event_repository.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_marker_icon.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_user_dot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('The highest-priority badge is selected and counts stop at 99+', () {
    final colors = ColorScheme.fromSeed(seedColor: Colors.blue);
    MapMarkerBadge? badge(int count, {required bool favorite}) =>
        markerAppearance(
          colors,
          (
            id: 'marker',
            eventId: count == 1 ? 'event' : null,
            title: null,
            latitude: 59.94,
            longitude: 30.31,
            count: count,
            selectionToken: null,
            bounds: null,
          ),
          (
            imageUrl: null,
            borderColor: null,
            shape: 'circle',
            isPast: false,
            isFavorite: favorite,
          ),
          selected: false,
        ).badge;

    expect(badge(1, favorite: false), isNull);
    expect(badge(1, favorite: true)?.kind, MapMarkerBadgeKind.favorite);
    expect(badge(2, favorite: true), (
      kind: MapMarkerBadgeKind.count,
      label: '2',
    ));
    expect(badge(99, favorite: true), (
      kind: MapMarkerBadgeKind.count,
      label: '99',
    ));
    expect(badge(100, favorite: true), (
      kind: MapMarkerBadgeKind.overflow,
      label: '99+',
    ));
  });

  test('Past native marker including badge and cover is monochrome', () async {
    const active = (
      isPast: false,
      badge: null,
      fill: Colors.red,
      ink: Colors.black,
      border: Colors.blue,
      selected: false,
    );
    final source = await drawNativeMarker(active, null, pixelRatio: 1);
    final imageBytes = await source.toByteData(format: ImageByteFormat.png);
    source.dispose();
    final image = await drawNativeMarker(
      (
        isPast: true,
        badge: (kind: MapMarkerBadgeKind.favorite, label: ''),
        fill: Colors.pink,
        ink: Colors.yellow,
        border: Colors.green,
        selected: true,
      ),
      imageBytes!.buffer.asUint8List(),
      pixelRatio: 1,
    );
    final rgba = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
    image.dispose();
    int opaque = 0;
    for (int i = 0; i < rgba.lengthInBytes; i += 4) {
      if (rgba.getUint8(i + 3) < 250) continue;
      opaque++;
      expect(rgba.getUint8(i), rgba.getUint8(i + 1));
      expect(rgba.getUint8(i), rgba.getUint8(i + 2));
    }
    expect(opaque, greaterThan(1000));
  });

  test('The category colors the outer edge even on a selected group', () async {
    const EventMarker group = (
      id: 'group',
      eventId: null,
      title: null,
      latitude: 59.94,
      longitude: 30.31,
      count: 2,
      selectionToken: null,
      bounds: null,
    );
    final colors = ColorScheme.fromSeed(seedColor: Colors.blue);
    const categoryRgba = 0x357a52ff;

    for (final selected in [false, true]) {
      final appearance = markerAppearance(colors, group, (
        imageUrl: null,
        borderColor: '#357A52',
        shape: 'circle',
        isPast: false,
        isFavorite: false,
      ), selected: selected);
      final image = await drawNativeMarker(appearance, null, pixelRatio: 1);
      try {
        final pixels = (await image.toByteData(
          format: ImageByteFormat.rawRgba,
        ))!;
        int pixel(int x, int y) => pixels.getUint32(4 * (y * image.width + x));
        expect(pixel(26, selected ? 3 : 5), categoryRgba);
        expect(pixel(42, 34), categoryRgba);
      } finally {
        image.dispose();
      }

      final dense = await drawNativeMarker(appearance, null, pixelRatio: 3);
      try {
        expect(dense.width, 156);
        expect(dense.height, 156);
        final pixels = (await dense.toByteData(
          format: ImageByteFormat.rawRgba,
        ))!;
        expect(
          pixels.getUint32(4 * ((selected ? 10 : 16) * dense.width + 79)),
          categoryRgba,
        );
      } finally {
        dense.dispose();
      }
    }
  });

  test(
    'Marker variants share the list thumbnail and preserve cover pixels',
    () async {
      const appearance = (
        isPast: false,
        badge: null,
        fill: Colors.black,
        ink: Colors.white,
        border: Colors.green,
        selected: false,
      );
      final source = await drawNativeMarker(appearance, null, pixelRatio: 1);
      final data = (await source.toByteData(format: ImageByteFormat.png))!;
      source.dispose();
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final key = MemoryImage(bytes);
      final cache = PaintingBinding.instance.imageCache;
      addTearDown(() => cache.evict(key));
      final first = await drawNativeMarker(appearance, bytes, pixelRatio: 1);
      first.dispose();
      expect(cache.containsKey(key), isTrue);
      final cached = cache.putIfAbsent(
        key,
        () => throw StateError('Expected decoded thumbnail'),
      );
      final selected = await drawNativeMarker(
        (
          isPast: false,
          badge: (kind: MapMarkerBadgeKind.favorite, label: ''),
          fill: Colors.red,
          ink: Colors.white,
          border: Colors.blue,
          selected: true,
        ),
        bytes,
        pixelRatio: 2,
      );
      try {
        expect(
          cache.putIfAbsent(key, () => throw StateError('Missing thumbnail')),
          same(cached),
        );
        final pixels = (await selected.toByteData())!;
        expect(
          pixels.getUint32(4 * (52 * selected.width + 52)),
          isNot(0xff0000ff),
        );
      } finally {
        selected.dispose();
      }
    },
  );

  test('The native location dot also uses the device pixel ratio', () async {
    final colors = ColorScheme.fromSeed(seedColor: Colors.blue);
    final image = await drawNativeUserDot(
      mapUserDotStyle(colors),
      pixelRatio: 2.75,
    );
    try {
      expect(image.width, 55);
      expect(image.height, 55);
    } finally {
      image.dispose();
    }
  });
}
