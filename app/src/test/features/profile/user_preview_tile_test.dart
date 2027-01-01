import 'package:dvizzh_app/features/profile/presentation/profile_avatar.dart';
import 'package:dvizzh_app/features/profile/presentation/user_preview_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Only three portraits and the unshown count fit a narrow tile', (
    tester,
  ) async {
    for (final total in [0, 1, 3, 4, 8, 1000]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 260,
                child: UserPreviewTile(
                  title: 'Друзья',
                  caption: 'Список',
                  total: total,
                  onTap: () {},
                  people: [
                    for (var i = 0; i < (total == 1000 ? 3 : total); i++)
                      (
                        id: '$i',
                        displayName: 'Имя $i',
                        username: '$i',
                        avatarUrl: null,
                        city: null,
                        bio: null,
                        createdAt: null,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final avatars = tester.widgetList<ProfileAvatar>(
        find.byType(ProfileAvatar),
      );
      expect(
        avatars.map((avatar) => avatar.profile.id),
        ['0', '1', '2'].take(total),
      );
      expect(
        find.textContaining('+'),
        total > 3 ? findsOneWidget : findsNothing,
      );
      if (total > 3) expect(find.text('+${total - 3}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
