import '../../profile/domain/profile.dart';
import 'event_editor.dart';
import 'participation.dart';

class EventRoster {
  EventRoster({
    required Iterable<Profile> organizers,
    required List<EventParticipant> people,
    required this.friendIds,
    required bool canReview,
  }) {
    final hosts = {for (final host in organizers) host.id: host};
    organizerIds = hosts.keys.toSet();
    bool isFriend(EventParticipant person) =>
        friendIds.contains(person.profile.id);
    // One stable partition for every section and the card preview.
    final ordered = people
        .where(isFriend)
        .followedBy(people.where((p) => !isFriend(p)));
    for (final person in ordered) {
      final profile = person.profile;
      final status = person.status;
      if (status == ParticipationStatus.cancelled) continue;
      if (status == ParticipationStatus.going ||
          status == ParticipationStatus.attended) {
        confirmed.add(profile);
      } else if (!canReview && person.actions.isEmpty) {
        // A personal application is visible on the card, not in the public roster.
        continue;
      }
      hosts.remove(profile.id);
      actions[profile.id] = person.actions;
      _groups.putIfAbsent(status, () => []).add(profile);
    }
    staff = hosts.values.toList();
  }

  final Set<String> friendIds;
  late final Set<String> organizerIds;
  late final List<Profile> staff;
  final confirmed = <Profile>[];
  final _groups = <ParticipationStatus, List<Profile>>{};
  final actions = <String, Set<ParticipantAction>>{};

  List<Profile> group(ParticipationStatus status) =>
      _groups[status] ?? const [];

  String get caption {
    final names = confirmed
        .takeWhile((p) => friendIds.contains(p.id))
        .take(2)
        .map((p) {
          final name = p.displayName.trim();
          return name.isEmpty ? p.username : name.split(RegExp(r'\s+')).first;
        })
        .toList();
    final remaining = confirmed.length - names.length;
    if (names.isEmpty) return participantCount(remaining);
    if (remaining == 0) return names.join(' и ');
    return "${names.join(', ')} и ещё ${participantCount(remaining)}";
  }

  static String participantCount(int count) {
    final word = switch (count % 100) {
      >= 11 && <= 14 => 'участников',
      _ => switch (count % 10) {
        1 => 'участник',
        >= 2 && <= 4 => 'участника',
        _ => 'участников',
      },
    };
    return '$count $word';
  }

  static List<Profile> search(List<Profile> profiles, String input) {
    final query = input.trim().toLowerCase();
    if (query.isEmpty) return profiles;
    return profiles
        .where(
          (p) =>
              p.displayName.toLowerCase().contains(query) ||
              '@${p.username.toLowerCase()}'.contains(query),
        )
        .toList();
  }
}
