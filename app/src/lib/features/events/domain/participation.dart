enum ParticipationStatus {
  invited('INVITED'),
  requested('REQUESTED'),
  going('GOING'),
  rejected('REJECTED'),
  cancelled('CANCELLED'),
  attended('ATTENDED'),
  noShow('NO_SHOW');

  const ParticipationStatus(this.id);
  final String id;

  static ParticipationStatus? fromId(Object? id) =>
      values.where((status) => status.id == id).firstOrNull;
}

enum ParticipationAction {
  join('JOIN'),
  request('REQUEST'),
  leave('LEAVE'),
  withdraw('WITHDRAW'),
  acceptInvitation('ACCEPT_INVITATION'),
  declineInvitation('DECLINE_INVITATION');

  const ParticipationAction(this.id);
  final String id;
}

enum ParticipantAction {
  approve('APPROVE'),
  reject('REJECT'),
  exclude('EXCLUDE'),
  restore('RESTORE'),
  reopen('REOPEN'),
  markAttended('MARK_ATTENDED'),
  markNoShow('MARK_NO_SHOW');

  const ParticipantAction(this.id);
  final String id;
}
