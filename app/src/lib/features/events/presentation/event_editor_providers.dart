import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/media_upload.dart';
import '../../../core/network/api_providers.dart';
import '../../auth/presentation/session_provider.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import '../data/api_event_editor_repository.dart';
import '../domain/event.dart';
import '../domain/event_editor.dart';
import 'event_providers.dart';
import 'map/map_point_providers.dart';

final eventEditorProvider = Provider<EventEditorRepository>((ref) {
  return ApiEventEditorRepository(ref.watch(apiClientProvider));
});

final eventParticipantsProvider = FutureProvider.autoDispose.family((
  ref,
  String id,
) {
  ref.watch(sessionProvider.select((session) => session.value?.id));
  return ref.watch(eventEditorProvider).participants(id);
});

void refreshEventEditorData(WidgetRef ref, String id, String userId) {
  ref.invalidate(eventDetailProvider(id));
  ref.read(mapPointCacheProvider).expire();
  ref.invalidate(eventFeedProvider);
  ref.invalidate(
    personalEventsProvider((userId: userId, list: PersonalEventList.organized)),
  );
  ref.invalidate(
    personalEventsProvider((userId: userId, list: PersonalEventList.drafts)),
  );
}

class EventSaveFlow {
  EventSaveFlow(this._repository, this._media, Event? existing)
    : _event = existing;

  final EventEditorRepository _repository;
  final MediaUpload _media;
  Event? _event;
  SelectedImage? _uploadedFile;
  String? _uploadedMediaId;

  String? get savedId => _event?.id;

  Future<Event> save({
    required String actorId,
    required EventInput input,
    required bool publish,
    SelectedImage? cover,
    required bool removeCover,
  }) async {
    var event = _event;
    event = event == null
        ? await _repository.createDraft(actorId, input)
        : await _repository.update(event.id, actorId, input);
    _event = event;
    if (cover != null && !identical(_uploadedFile, cover)) {
      _uploadedMediaId = await _media.upload(actorId, cover);
      _uploadedFile = cover;
    }
    if (cover != null && event.coverMediaId != _uploadedMediaId) {
      event = await _repository.setCover(event.id, actorId, _uploadedMediaId);
      _event = event;
    } else if (removeCover && event.coverMediaId != null) {
      event = await _repository.setCover(event.id, actorId, null);
      _event = event;
    }
    if (publish && event.status == 'DRAFT') {
      event = await _repository.publish(event.id, actorId);
      _event = event;
    }
    return event;
  }
}
