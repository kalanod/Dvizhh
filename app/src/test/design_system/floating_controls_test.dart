import 'package:dvizzh_app/design_system/app_segmented_control.dart';
import 'package:dvizzh_app/design_system/app_text_field.dart';
import 'package:dvizzh_app/design_system/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('The segment tracks a drag and commits the choice on release', (
    tester,
  ) async {
    var value = 0;
    final changes = <int>[];
    await tester.pumpWidget(
      _host(
        Center(
          child: SizedBox(
            width: 280,
            child: StatefulBuilder(
              builder: (context, setState) => AppSegmentedControl<int>(
                options: const {0: 'Очное', 1: 'Онлайн', 2: 'Гибридное'},
                value: value,
                onChanged: (choice) {
                  changes.add(choice);
                  setState(() => value = choice);
                },
              ),
            ),
          ),
        ),
      ),
    );
    final bubble = find.descendant(
      of: find.byType(AppSegmentedControl<int>),
      matching: find.byType(AnimatedPositioned),
    );
    final start = tester.getCenter(bubble);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(63, 0));
    await tester.pump();
    expect(tester.getCenter(bubble).dx, greaterThan(start.dx + 40));
    expect(changes, isEmpty);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(changes, [1]);

    await tester.tap(find.text('Гибридное'));
    await tester.pumpAndSettle();
    expect(changes, [1, 2]);
  });

  testWidgets('Fields retain their label or hide the hint and clear errors', (
    tester,
  ) async {
    final title = TextEditingController();
    final search = TextEditingController();
    addTearDown(title.dispose);
    addTearDown(search.dispose);
    final form = GlobalKey<FormState>();

    await tester.pumpWidget(
      _host(
        Form(
          key: form,
          child: Column(
            children: [
              AppTextField(
                controller: title,
                label: 'Название',
                validator: (value) =>
                    value!.isEmpty ? 'Укажите название' : null,
              ),
              AppTextField(
                controller: search,
                label: 'Поиск событий',
                labelMode: AppFieldLabel.placeholder,
              ),
            ],
          ),
        ),
      ),
    );

    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    final error = find.text('Укажите название');
    final card = find
        .descendant(
          of: find.byType(AppTextField).first,
          matching: find.byType(AnimatedContainer),
        )
        .first;
    expect(tester.getRect(card).contains(tester.getCenter(error)), isTrue);

    await tester.enterText(find.byType(TextFormField).first, 'Прогулка');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(find.text('Название'), findsOneWidget);

    final searchField = find.byType(TextFormField).last;
    final hint = find.text('Поиск событий');
    await tester.tap(searchField);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: hint, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity,
      1,
    );
    await tester.enterText(searchField, 'Выставка');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: hint, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity,
      0,
    );
  });
}
