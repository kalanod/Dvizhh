import 'package:material_ui/material_ui.dart';

import '../../profile/domain/profile.dart';
import '../../profile/presentation/user_list.dart';
import '../domain/event_roster.dart';
import '../domain/participation.dart';

typedef ReviewParticipant = Future<void> Function(
  String userId,
  ParticipantAction action,
);

class EventParticipantList extends StatefulWidget {
  const EventParticipantList({
    super.key,
    required this.roster,
    required this.query,
    this.onReview,
  });
  final EventRoster roster;
  final String query;
  final ReviewParticipant? onReview;

  @override
  State<EventParticipantList> createState() => _EventParticipantListState();
}

class _EventParticipantListState extends State<EventParticipantList> {
  bool _showRejected = false;

  @override
  Widget build(BuildContext context) {
    final roster = widget.roster;
    final query = widget.query;
    final review = widget.onReview;

    UserListSection section(
      String title,
      List<Profile> profiles, {
      bool pending = false,
      bool collapsible = false,
    }) {
      final people = EventRoster.search(profiles, query);
      final canCollapse = collapsible && query.trim().isEmpty;
      return UserListSection(
        key: ValueKey(title),
        title: title,
        count: people.length,
        highlighted: pending,
        collapsed: canCollapse && !_showRejected,
        onToggle: canCollapse
            ? () => setState(() => _showRejected = !_showRejected)
            : null,
        entryAt: (index) {
          final person = people[index];
          return UserListEntry(
            person,
            badges: {
              if (roster.friendIds.contains(person.id)) UserBadge.friend,
              if (roster.organizerIds.contains(person.id)) UserBadge.organizer,
            },
            actions: [
              if (review != null)
                for (final action
                    in roster.actions[person.id] ?? const <ParticipantAction>{})
                  action.button(() => review(person.id, action)),
            ],
          );
        },
      );
    }

    return UserList(
      emptyText: query.trim().isEmpty
          ? 'Пока нет участников'
          : 'Никого не нашли',
      sections: [
        section(
          'Заявки',
          roster.group(ParticipationStatus.requested),
          pending: true,
        ),
        section(
          roster.staff.length == 1 ? 'Организатор' : 'Организаторы',
          roster.staff,
        ),
        section('Идут', roster.group(ParticipationStatus.going)),
        section('Приглашены', roster.group(ParticipationStatus.invited)),
        section('Посетили', roster.group(ParticipationStatus.attended)),
        section('Не пришли', roster.group(ParticipationStatus.noShow)),
        section(
          'Отклонённые',
          roster.group(ParticipationStatus.rejected),
          collapsible: true,
        ),
      ],
    );
  }
}

extension on ParticipantAction {
  UserListAction button(Future<void> Function() run) {
    final (label, icon) = switch (this) {
      ParticipantAction.approve => ('Подтвердить заявку', Icons.check_rounded),
      ParticipantAction.reject => ('Отклонить заявку', Icons.close_rounded),
      ParticipantAction.exclude => ('Исключить', Icons.close_rounded),
      ParticipantAction.restore => (
        'Восстановить участие',
        Icons.person_add_alt_1_rounded,
      ),
      ParticipantAction.reopen => ('Вернуть в заявки', Icons.undo_rounded),
      ParticipantAction.markAttended => ('Посетил', Icons.how_to_reg_rounded),
      ParticipantAction.markNoShow => ('Не пришёл', Icons.person_off_outlined),
    };
    return UserListAction(
      label,
      run,
      icon: icon,
      primary: this == ParticipantAction.approve,
      pinned: this == ParticipantAction.exclude,
    );
  }
}
