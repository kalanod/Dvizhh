import 'dart:ui' as ui;

/// MapKit receives raw pixels, while the map artwork is sized in logical points.
Future<ui.Image> rasterizeMapIcon({
  required double logicalSize,
  required double pixelRatio,
  required void Function(ui.Canvas) paint,
}) async {
  final pixelSize = (logicalSize * pixelRatio).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(pixelSize / logicalSize);
  paint(canvas);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(pixelSize, pixelSize);
  } finally {
    picture.dispose();
  }
}
