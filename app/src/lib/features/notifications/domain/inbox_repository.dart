import '../../events/domain/event.dart';

typedef EventNotification = ({
  String id,
  String eventId,
  String title,
  String kind,
  bool read,
  DateTime createdAt,
});
typedef Invitation = ({
  String id,
  String inviteeId,
  String? inviteeName,
  String status,
  String? message,
});
typedef InvitationCard = ({Invitation invitation, Event event});

abstract interface class InboxRepository {
  Future<List<EventNotification>> notifications(
    String userId, {
    required int offset,
    required int limit,
  });
  Future<List<InvitationCard>> incoming(
    String userId, {
    required int offset,
    required int limit,
  });
  Future<List<Invitation>> sent(
    String eventId,
    String actorId, {
    required int offset,
    required int limit,
  });
  Future<void> read(String userId, String id);
  Future<void> invite(String eventId, String actorId, String inviteeId);
  Future<void> respond(String id, String userId, bool accept);
  Future<void> revoke(String id, String actorId);
}
