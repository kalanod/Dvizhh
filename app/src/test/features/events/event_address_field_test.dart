import 'dart:async';

import 'package:dvizzh_app/features/events/domain/event_editor.dart';
import 'package:dvizzh_app/features/events/presentation/event_address_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PlaceSuggestion _suggestion(String address) =>
    (title: address, subtitle: '', address: address, uri: '');

void main() {
  testWidgets('Address suggestions wait for typing and discard old results', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final requests = <String, Completer<List<PlaceSuggestion>>>{};
    PlaceSuggestion? selected;
    var locateCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 340,
              child: EventAddressField(
                controller: controller,
                enabled: true,
                locating: false,
                suggest: (text) =>
                    (requests[text] = Completer<List<PlaceSuggestion>>())
                        .future,
                onSelected: (place) => selected = place,
                onLocate: () => locateCalls++,
                onChanged: (_) {},
                validator: (_) => null,
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(TextFormField);
    await tester.enterText(field, 'Невский');
    await tester.pump(const Duration(milliseconds: 349));
    expect(requests, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests.keys, ['Невский']);

    await tester.enterText(field, 'Невский 28');
    await tester.pump(const Duration(milliseconds: 350));
    expect(requests.keys, ['Невский', 'Невский 28']);
    const latest = 'Невский проспект, 28';
    requests['Невский 28']!.complete([_suggestion(latest)]);
    await tester.pumpAndSettle();
    final option = find.text(latest);
    expect(option, findsOneWidget);
    expect(
      tester.getTopLeft(option).dy,
      greaterThan(tester.getBottomLeft(field).dy),
    );

    requests['Невский']!.complete([_suggestion('Невский проспект')]);
    await tester.pumpAndSettle();
    expect(find.text('Невский проспект'), findsNothing);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(selected?.address, latest);
    expect(option, findsNothing);

    final locate = find.byTooltip('Моё местоположение');
    expect(tester.getRect(field).contains(tester.getCenter(locate)), isTrue);
    await tester.tap(locate);
    expect(locateCalls, 1);
  });

  testWidgets('Address suggestions open above a field close to the keyboard', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 220 * tester.view.devicePixelRatio,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 340,
              child: EventAddressField(
                controller: controller,
                enabled: true,
                locating: false,
                suggest: (_) async => [_suggestion('Дворцовая площадь')],
                onSelected: (_) {},
                onLocate: () {},
                onChanged: (_) {},
                validator: (_) => null,
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(TextFormField);
    await tester.enterText(field, 'Дворцовая');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final option = find.text('Дворцовая площадь');
    expect(option, findsOneWidget);
    expect(
      tester.getBottomLeft(option).dy,
      lessThan(tester.getTopLeft(field).dy),
    );
  });
}
