import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a shorter swipe starts a fling at the lowered threshold', (
    tester,
  ) async {
    Future<List<MapEvent>> swipe(
      InteractionOptions interaction,
      double speed,
    ) async {
      final events = <MapEvent>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: FlutterMap(
            options: MapOptions(
              interactionOptions: interaction,
              onMapEvent: events.add,
            ),
            children: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.fling(find.byType(FlutterMap), const Offset(95, 0), speed);
      await tester.pumpAndSettle();
      return events;
    }

    const rasterInteraction = InteractionOptions(
      flingAnimationMinVelocity: 400,
    );
    final defaultEvents = await swipe(const InteractionOptions(), 550);
    expect(
      defaultEvents.whereType<MapEventFlingAnimationNotStarted>(),
      isNotEmpty,
    );

    final rasterEvents = await swipe(rasterInteraction, 550);
    expect(rasterEvents.whereType<MapEventFlingAnimationStart>(), isNotEmpty);
    expect(rasterEvents.whereType<MapEventFlingAnimationEnd>(), isNotEmpty);

    final slowerEvents = await swipe(rasterInteraction, 300);
    expect(
      slowerEvents.whereType<MapEventFlingAnimationNotStarted>(),
      isNotEmpty,
    );
  });
}
