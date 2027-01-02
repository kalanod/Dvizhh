import 'package:dvizzh_app/features/events/domain/participation.dart';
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
  createdAt: null,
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
            (
              profile: person(name),
              status: ParticipationStatus.going,
              actions: <ParticipantAction>{},
            ),
          (
            profile: person('А'),
            status: ParticipationStatus.requested,
            actions: <ParticipantAction>{},
          ),
          (
            profile: person('Я'),
            status: ParticipationStatus.rejected,
            actions: <ParticipantAction>{},
          ),
        ],
        friendIds: {'Кирилл', 'Андрей', 'Е'},
        canReview: true,
      );
      expect(roster.confirmed.map((p) => p.id), [
        'Андрей',
        'Кирилл',
        'Е',
        'Анна',
        'Б',
        'В',
        'Г',
        'Д',
      ]);
      expect(roster.caption, 'Андрей, Кирилл и ещё 6 участников');
      expect(roster.group(ParticipationStatus.going).first.id, 'Андрей');
      expect(roster.staff.single.id, 'Алла');
      expect(roster.organizerIds, {'Анна', 'Алла'});
      expect(roster.group(ParticipationStatus.requested).single.id, 'А');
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
