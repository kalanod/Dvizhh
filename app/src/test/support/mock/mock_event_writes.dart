part of 'mock_server.dart';

extension _MockEventWrites on MockServer {
  bool _isOrganizer(String id, String? userId) =>
      userId != null && (events[id]?['organizer'] as Json?)?['id'] == userId;

  Map<String, String> _transitions(String? status) => switch (status) {
    'REQUESTED' => {'APPROVE': 'GOING', 'REJECT': 'REJECTED'},
    'GOING' => {
      'EXCLUDE': 'REJECTED',
      'MARK_ATTENDED': 'ATTENDED',
      'MARK_NO_SHOW': 'NO_SHOW',
    },
    'REJECTED' => {'RESTORE': 'GOING', 'REOPEN': 'REQUESTED'},
    'ATTENDED' => {'MARK_NO_SHOW': 'NO_SHOW'},
    'NO_SHOW' => {'MARK_ATTENDED': 'ATTENDED'},
    _ => const {},
  };

  MockResponse? _writeEvent(
    String method,
    List<String> path,
    Json data,
    Uri uri,
    String? userId,
  ) {
    switch ((method, path)) {
      case ('POST', ['events', 'drafts'])
          when userId != null && data['organizer_id'] == userId:
        final id = 'event-${events.length + 1}';
        events[id] = {
          'id': id,
          'occurrence_id': 'occurrence-$id',
          'organizer': _accounts.profiles[userId],
          'status': 'DRAFT',
          ..._fields(data),
        };
        return reply(eventFor(id, userId), 201);
      case ('PUT', ['events', final id])
          when _isOrganizer(id, userId) &&
              uri.queryParameters['actor_id'] == userId:
        events[id]!.addAll(_fields(data));
        _notifyEventChanged(id, userId!, 'EVENT_UPDATED');
        return reply(eventFor(id, userId));
      case ('POST', ['events', final id, 'publish' || 'cancel'])
          when _isOrganizer(id, userId) && data['actor_id'] == userId:
        final publishing = path.last == 'publish';
        final status = events[id]!['status'];
        if ((publishing && status != 'DRAFT') ||
            (!publishing && status != 'PUBLISHED')) {
          return reply({
            'detail': 'Действие недоступно для этого события.',
          }, 409);
        }
        events[id]!['status'] = publishing ? 'PUBLISHED' : 'CANCELLED';
        if (!publishing) _notifyEventChanged(id, userId!, 'EVENT_CANCELLED');
        return reply(eventFor(id, userId));
      case ('PUT', ['events', final id, 'cover'])
          when _isOrganizer(id, userId) &&
              uri.queryParameters['actor_id'] == userId:
        final mediaId = data['media_id'] as String?;
        events[id]!['cover_media_id'] = mediaId;
        events[id]!['cover_url'] = mediaId == null
            ? null
            : '/api/media/$mediaId/content';
        return reply(eventFor(id, userId));
      case ('GET', ['events', final id, 'participants'])
          when events.containsKey(id):
        final manager = _isOrganizer(id, userId);
        return reply([
          for (final entry
              in (_participation[id] ?? <String, String>{}).entries)
            if (manager ||
                entry.value == 'GOING' ||
                entry.value == 'ATTENDED' ||
                entry.key == userId)
              {
                ...participant(entry.key, entry.value),
                'available_actions': manager
                    ? _transitions(entry.value).keys.toList()
                    : <String>[],
              },
          if (manager)
            for (final item in _invitations.values)
              if (item['event_id'] == id && item['status'] == 'PENDING')
                participant(item['invitee_user_id'] as String, 'INVITED'),
        ]);
      case ('PATCH', ['events', final id, 'participants', final uid])
          when _isOrganizer(id, userId) && data['actor_id'] == userId:
        final status = _transitions(_participation[id]?[uid])[data['action']];
        if (status == null) return _conflict();
        _participation[id]![uid] = status;
        return reply(participant(uid, status));
      case ('GET', ['maps', 'suggest']):
        final text = uri.queryParameters['text'] ?? '';
        return reply([
          if (text.isNotEmpty)
            {
              'title': text,
              'subtitle': 'Санкт-Петербург',
              'address': text,
              'uri': 'mock:place',
            },
        ]);
      case ('GET', ['maps', 'geocode']):
        final query = uri.queryParameters['query'] ?? '';
        final coordinates = query.split(',').map(double.tryParse).toList();
        return reply({
          'country': 'Россия',
          'address_line':
              coordinates.length == 2 &&
                  coordinates.every((part) => part != null)
              ? 'Санкт-Петербург, Невский проспект, 28'
              : query,
          'city': 'Санкт-Петербург',
          'latitude': '59.94',
          'longitude': '30.31',
        });
      default:
        return null;
    }
  }

  Json _fields(Json input) {
    final tagIds = input['tag_ids'] as List? ?? const [];
    final price = input['price']?.toString() ?? '0';
    return {
      for (final entry in input.entries)
        if (entry.key != 'organizer_id' && entry.key != 'tag_ids')
          entry.key: entry.value,
      'tags': [
        for (final tag in mockTags)
          if (tagIds.contains(tag['id'])) tag,
      ],
      'price': price,
      'price_type': num.parse(price) > 0 ? 'PAID' : 'FREE',
      'currency': 'RUB',
    };
  }
}

extension _MockMediaWrites on MockServer {
  MockResponse? _handleMedia(
    String method,
    List<String> path,
    Object? body,
    String? userId,
    Uri uri,
  ) {
    switch ((method, path)) {
      case ('GET', ['events', _, 'gallery']) when userId != null:
        return reply({
          'items': [],
          'can_upload': true,
          'has_more': false,
          'total': 0,
        });
      case ('GET', ['media', 'config']):
        return reply({
          'max_bytes': 10485760,
          'formats': ['JPEG', 'PNG', 'WebP'],
        });
      case ('GET', ['media', final id, 'content']) when _media.containsKey(id):
        return reply(_media[id]);
      case ('POST', ['media'])
          when body is Uint8List &&
              userId != null &&
              uri.queryParameters['user_id'] == userId:
        if (body.isEmpty) return reply({'detail': 'Файл пуст.'}, 422);
        if (body.length > 10485760) return reply(null, 413);
        final id = 'media-${_media.length + 1}';
        _media[id] = body;
        return reply({'id': id, 'content_url': '/api/media/$id/content'}, 201);
      case ('PUT', ['users', final uid, 'avatar'])
          when uid == userId && _accounts.profiles.containsKey(uid):
        final mediaId = jsonBody(body)['media_id'] as String?;
        final profile = _accounts.profiles[uid]!;
        profile['avatar_media_id'] = mediaId;
        profile['avatar_url'] = mediaId == null
            ? null
            : '/api/media/$mediaId/content';
        return reply(profile);
      default:
        return null;
    }
  }
}
