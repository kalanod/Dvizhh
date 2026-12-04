import 'package:dvizzh_app/design_system/app_dropdown_field.dart';
import 'package:dvizzh_app/design_system/app_field_frame.dart';
import 'package:dvizzh_app/design_system/app_segmented_control.dart';
import 'package:dvizzh_app/design_system/app_text_field.dart';
import 'package:dvizzh_app/design_system/app_theme.dart';
import 'package:dvizzh_app/design_system/floating_list_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('Panel snaps to preview once while its rows rebuild', (
    tester,
  ) async {
    final panel = FloatingListPanelController();
    final revision = ValueNotifier(0);
    addTearDown(panel.dispose);
    addTearDown(revision.dispose);

    const previewHeight = FloatingListPanel.headerHeight + 160;
    await tester.pumpWidget(
      _host(
        ValueListenableBuilder<int>(
          valueListenable: revision,
          builder: (context, value, _) => FloatingListPanel(
            controller: panel,
            title: 'Движи рядом',
            previewBodyHeight: 160,
            restingBottomInset: 0,
            slivers: [
              SliverFixedExtentList.builder(
                itemExtent: 64,
                itemCount: 20,
                itemBuilder: (_, index) => Text('Event $index ($value)'),
              ),
            ],
          ),
        ),
      ),
    );
    panel.showFull(tester.element(find.byType(FloatingListPanel)));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Движи рядом')),
    );
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 210));
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pump();

    var previous = panel.pixels;
    expect(previous, greaterThan(previewHeight));
    for (var frame = 0; frame < 20; frame++) {
      revision.value++;
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        panel.pixels,
        inInclusiveRange(previewHeight - .01, previous + .01),
      );
      previous = panel.pixels;
    }
    expect(panel.pixels, closeTo(previewHeight, .01));
  });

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
                options: const {0: 'Один', 1: 'Второй', 2: 'Третий вариант'},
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
    final firstWidth = tester.getSize(bubble).width;
    final second = tester.getCenter(find.text('Второй'));
    final gesture = await tester.startGesture(start);
    await gesture.moveTo(Offset.lerp(start, second, .5)!);
    await tester.pump();
    expect(tester.getCenter(bubble).dx, closeTo((start.dx + second.dx) / 2, 1));
    expect(tester.getSize(bubble).width, greaterThan(firstWidth));
    expect(changes, isEmpty);

    await gesture.moveTo(second);
    await tester.pump();

    await gesture.up();
    await tester.pumpAndSettle();
    expect(changes, [1]);

    final secondWidth = tester.getSize(bubble).width;
    final third = find.text('Третий вариант');
    final thirdWidth = tester
        .getSize(find.ancestor(of: third, matching: find.byType(InkWell)).first)
        .width;
    await tester.tap(third);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getSize(bubble).width, greaterThan(secondWidth));
    expect(tester.getSize(bubble).width, lessThan(thirdWidth));
    await tester.pumpAndSettle();
    expect(tester.getSize(bubble).width, closeTo(thirdWidth, .01));
    expect(changes, [1, 2]);

    await tester.tap(find.text('Один'));
    await tester.pumpAndSettle();
    expect(tester.getSize(bubble).width, closeTo(firstWidth, .01));
  });

  testWidgets(
    'Scrollable track centers the paging indicator between its ends',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(270, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final page = ValueNotifier<double>(0);
      addTearDown(page.dispose);
      await tester.pumpWidget(
        _host(
          ValueListenableBuilder<double>(
            valueListenable: page,
            builder: (context, position, _) => AppSegmentedControl<int>(
              options: const {
                0: 'Избранное',
                1: 'Участвую',
                2: 'Заявки',
                3: 'Организую',
                4: 'Черновики',
              },
              scrollable: true,
              scrollPadding: const EdgeInsets.symmetric(horizontal: 12),
              value: position.round(),
              position: position,
              onChanged: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewport = find.byType(SingleChildScrollView);
      final bubble = find.byType(AnimatedPositioned);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final middle = tester.getCenter(viewport).dx;
      expect(position.pixels, 0);
      expect(tester.getCenter(bubble).dx, lessThan(middle));

      page.value = 1.5;
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(position.pixels, lessThan(position.maxScrollExtent));
      expect(tester.getCenter(bubble).dx, closeTo(middle, .01));
      final previousOffset = position.pixels;
      final previousWidth = tester.getSize(bubble).width;

      page.value = 2.5;
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(previousOffset));
      expect(tester.getCenter(bubble).dx, closeTo(middle, .01));
      expect(tester.getSize(bubble).width, isNot(closeTo(previousWidth, .01)));

      page.value = 4;
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(position.maxScrollExtent, .01));
      expect(tester.getCenter(bubble).dx, greaterThan(middle));
    },
  );

  testWidgets('Scrollable track has inset ends and clips at the viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final selected = ValueNotifier<int>(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2.5)),
            child: ValueListenableBuilder<int>(
              valueListenable: selected,
              builder: (context, value, _) => AppSegmentedControl<int>(
                options: const {
                  0: 'Избранное',
                  1: 'Участвую',
                  2: 'Заявки',
                  3: 'Организую',
                  4: 'Черновики',
                },
                scrollable: true,
                scrollPadding: const EdgeInsets.symmetric(horizontal: 12),
                value: value,
                onChanged: null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewport = find.byType(SingleChildScrollView);
    final track = find.descendant(
      of: viewport,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                AppTheme.light.colorScheme.surfaceContainer,
      ),
    );
    final visible = tester.getRect(viewport);
    expect(visible.left, 0);
    expect(visible.right, 320);
    expect(tester.getRect(track).left, closeTo(12, .01));

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent / 2);
    await tester.pump();
    expect(tester.getRect(track).left, lessThan(visible.left));
    expect(tester.getRect(track).right, greaterThan(visible.right));

    selected.value = 4;
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(position.maxScrollExtent, .01));
    expect(tester.getRect(track).right, closeTo(visible.right - 12, .01));

    selected.value = 0;
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(tester.getRect(track).left, closeTo(12, .01));
  });

  testWidgets('Single-line text fields and dropdowns use the same height', (
    tester,
  ) async {
    final title = TextEditingController();
    final search = TextEditingController();
    addTearDown(title.dispose);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            AppTextField(controller: title, label: 'Название', maxLength: 200),
            AppTextField(
              controller: search,
              label: 'Поиск',
              labelMode: AppFieldLabel.placeholder,
              suffixIcon: IconButton(
                onPressed: () {},
                icon: const Icon(Icons.search),
              ),
            ),
            AppDropdownField<String>(
              label: 'Тематика',
              initialValue: 'all',
              items: const [
                DropdownMenuItem(value: 'all', child: Text('Все тематики')),
              ],
              onChanged: (_) {},
            ),
            AppTextField(controller: title, label: 'Описание', maxLines: 4),
          ],
        ),
      ),
    );

    final frames = find.byType(AppFieldFrame);
    final height = tester.getSize(frames.at(2)).height;
    expect(height, inInclusiveRange(48, 52));
    expect(tester.getSize(frames.at(0)).height, closeTo(height, .01));
    expect(tester.getSize(frames.at(1)).height, closeTo(height, .01));
    expect(tester.getSize(frames.at(3)).height, greaterThan(height));

    await tester.enterText(find.byType(TextFormField).first, 'Событие');
    await tester.pumpAndSettle();
    expect(tester.getSize(frames.at(0)).height, closeTo(height, .01));
    expect(title.text, 'Событие');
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
