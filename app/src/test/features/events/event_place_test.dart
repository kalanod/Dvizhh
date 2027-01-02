import 'package:dvizzh_app/design_system/scrolling_text.dart';
import 'package:dvizzh_app/features/events/domain/event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const local = (city: 'Москва', country: 'Россия');
  test('Only matching locality components are removed', () {
    const place = EventPlace(
      name: 'Клуб',
      city: 'Москва',
      address: 'Россия, г. Москва, улица Москвы, 4',
    );
    expect(place.labelFor(local), 'Клуб, улица Москвы, 4');
    expect(
      place.labelFor((city: 'Тула', country: 'РФ')),
      'Клуб, г. Москва, улица Москвы, 4',
    );
    expect(place.labelFor((city: 'Берлин', country: 'Германия')), place.label);
    expect(place.label, 'Клуб, Россия, г. Москва, улица Москвы, 4');
    expect(const EventPlace(city: 'Москва').labelFor(local), 'Москва');
    expect(
      const EventPlace(city: 'Тула', address: 'Советская, 1').labelFor(local),
      'Тула, Советская, 1',
    );
    expect(
      const EventPlace(address: 'США, Москва, Мейн-стрит').labelFor(local),
      'США, Москва, Мейн-стрит',
    );
    expect(
      const EventPlace(address: 'Россия, МОСКВА, площадь').labelFor(local),
      'площадь',
    );
  });

  testWidgets(
    'Only overflowing text moves, reverses and respects reduced motion',
    (tester) async {
      const long = 'Очень длинное название улицы, дом 123, корпус 8';
      Future<void> show(String text, {bool reduced = false}) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(disableAnimations: reduced),
                  child: SizedBox(
                    width: 132,
                    height: 48,
                    child: ScrollingText(text),
                  ),
                ),
              ),
            ),
          );
      await show(long);
      final line = find.text(long);
      final start = tester.getTopLeft(line).dx;
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pump(const Duration(milliseconds: 900));
      expect(tester.getTopLeft(line).dx, lessThan(start));
      final duration = tester.getSize(line).width - 132;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(line).dx, closeTo(start - duration, 1));
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(line).dx, closeTo(start, 1));
      await show(long, reduced: true);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      await show('Дом');
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    },
  );
}
