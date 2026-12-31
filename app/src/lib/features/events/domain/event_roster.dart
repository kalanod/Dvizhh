import '../../profile/domain/profile.dart';
import 'event_editor.dart';

class EventRoster {
  EventRoster({
    required Iterable<Profile> organizers,
    required List<EventParticipant> people,
    required this.friendIds,
    required bool canReview,
  }) {
    final hosts = {for (final host in organizers) host.id: host};
    organizerIds = hosts.keys.toSet();
    final friends = <Profile>[];
    final other = <Profile>[];
    for (final person in people) {
      final profile = person.profile;
      if (person.status == 'GOING') {
        hosts.remove(profile.id);
        (friendIds.contains(profile.id) ? friends : other).add(profile);
      } else if (person.status == 'REQUESTED' && canReview) {
        requests.add(profile);
      }
    }
    going = [...friends, ...other];
    staff = hosts.values.toList();
  }

  final Set<String> friendIds;
  late final Set<String> organizerIds;
  late final List<Profile> staff, going;
  final requests = <Profile>[];

  List<Profile> get preview => (going.isEmpty ? staff : going).take(5).toList();

  String get caption {
    final names = going.takeWhile((p) => friendIds.contains(p.id)).take(2).map((
      p,
    ) {
      final name = p.displayName.trim();
      return name.isEmpty ? p.username : name.split(RegExp(r'\s+')).first;
    }).toList();
    final remaining = going.length - names.length;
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
