import 'dart:typed_data';

import 'package:dvizzh_app/core/media/media_upload.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/events/domain/participation.dart';
import 'package:dvizzh_app/features/events/presentation/event_editor_providers.dart';
import 'package:dvizzh_app/features/events/presentation/event_providers.dart';
import 'package:dvizzh_app/features/notifications/presentation/inbox_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_api.dart';

void main() {
  test('Local API shares invitations, participation, media and updates across accounts', () async {
    final container = createApiTestContainer();
    final auth = container.read(authRepositoryProvider);
    final inbox = container.read(inboxRepositoryProvider);
    final events = container.read(eventRepositoryProvider);
    final editor = container.read(eventEditorProvider);
    final media = container.read(mediaUploadProvider);

    final organizer = await auth.login('maria', 'demo12345');
    const eventId = 'event-1';
    await inbox.invite(eventId, organizer.id, 'demo-user');
    final sent = await inbox.sent(eventId, organizer.id, offset: 0, limit: 20);
    expect(sent.single.status, 'PENDING');
    final pending = (await editor.participants(eventId)).single;
    expect(pending.status, ParticipationStatus.invited);
    expect(pending.actions, isEmpty);
    expect(pending.profile.id, 'demo-user');
    await auth.logout();

    final guest = await auth.login('demo', 'demo12345');
    final incoming = await inbox.incoming(guest.id, offset: 0, limit: 20);
    expect(incoming.single.event.id, eventId);
    expect(
      incoming.single.event.participationStatus,
      ParticipationStatus.invited,
    );
    expect(incoming.single.event.invitationId, incoming.single.invitation.id);
    expect(incoming.single.event.availableActions, {
      ParticipationAction.acceptInvitation,
      ParticipationAction.declineInvitation,
    });
    expect(incoming.single.event.participantsCount, 0);
    await inbox.respond(incoming.single.invitation.id, guest.id, true);
    expect(
      (await events.get(eventId, viewerId: guest.id)).participationStatus,
      ParticipationStatus.going,
    );
    expect(await inbox.incoming(guest.id, offset: 0, limit: 20), isEmpty);
    await auth.logout();

    await auth.login('maria', 'demo12345');
    final id = await media.upload(organizer.id, (
      name: 'cover.png',
      bytes: Uint8List.fromList([1, 2, 3]),
    ));
    expect((await editor.setCover(eventId, organizer.id, id)).coverMediaId, id);
    await editor.cancel(eventId, organizer.id);
    await auth.logout();

    await auth.login('demo', 'demo12345');
    final notices = await inbox.notifications(guest.id, offset: 0, limit: 20);
    expect(notices.single.kind, 'EVENT_CANCELLED');
    expect(notices.single.read, isFalse);
    await inbox.read(guest.id, notices.single.id);
    expect(
      (await inbox.notifications(guest.id, offset: 0, limit: 20)).single.read,
      isTrue,
    );
  });
}
