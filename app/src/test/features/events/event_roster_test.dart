import 'package:dvizzh_app/features/events/domain/event_roster.dart';
import 'package:dvizzh_app/features/profile/domain/profile.dart';
import 'package:flutter_test/flutter_test.dart';

Profile person(String id) => (
  id: id,
  username: id,
  displayName: '$id Тест',
  city: null,
  bio: null,
  avatarUrl: null,
);

void main() {
  test(
    'Preview prioritizes friends and counts only confirmed participants',
    () {
      final roster = EventRoster(
        organizers: [person('Анна'), person('Алла')],
        people: [
          for (final name in [
            'Анна',
            'Б',
            'В',
            'Г',
            'Д',
            'Андрей',
            'Кирилл',
            'Е',
          ])
            (profile: person(name), status: 'GOING'),
          (profile: person('А'), status: 'REQUESTED'),
          (profile: person('Я'), status: 'REJECTED'),
        ],
        friendIds: {'Кирилл', 'Андрей', 'Е'},
        canReview: true,
      );
      expect(roster.preview.map((p) => p.id), [
        'Андрей',
        'Кирилл',
        'Е',
        'Анна',
        'Б',
      ]);
      expect(roster.caption, 'Андрей, Кирилл и ещё 6 участников');
      expect(roster.staff.single.id, 'Алла');
      expect(roster.organizerIds, {'Анна', 'Алла'});
      expect(roster.requests.single.id, 'А');
    },
  );
  test('Count uses Russian plurals', () {
    expect([1, 2, 11, 14, 21].map(EventRoster.participantCount), [
      '1 участник',
      '2 участника',
      '11 участников',
      '14 участников',
      '21 участник',
    ]);
  });
}
