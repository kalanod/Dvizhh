part of 'mock_server.dart';

typedef _FriendPair = ({String low, String high});

_FriendPair _pair(String a, String b) =>
    a.compareTo(b) < 0 ? (low: a, high: b) : (low: b, high: a);

extension _MockSocial on MockServer {
  bool _areFriends(String one, String two) =>
      _friends[_pair(one, two)]?['status'] == 'ACCEPTED';

  MockResponse? _handleSocial(
    String method,
    List<String> path,
    Json data,
    Uri uri,
    String? userId,
  ) {
    switch ((method, path)) {
      case ('GET', ['users', final uid, 'friends', 'requests'])
          when uid == userId:
        final incoming = uri.queryParameters['direction'] != 'outgoing';
        final requests = <Json>[
          for (final entry in _friends.entries)
            if ((entry.key.low == uid || entry.key.high == uid) &&
                entry.value['status'] == 'PENDING' &&
                ((entry.value['requested_by_user_id'] != uid) == incoming))
              {
                'user':
                    _accounts.profiles[entry.key.low == uid
                        ? entry.key.high
                        : entry.key.low],
                'friendship': entry.value,
              },
        ];
        return reply(offsetPage(requests, uri));
      case ('GET', ['users', final uid, 'friends']) ||
              ('GET', ['users', final uid, 'friends', 'preview']) ||
              ('GET', ['users', final uid, 'friends', 'search'])
          when uid == userId:
        final query = (uri.queryParameters['q'] ?? '').toLowerCase();
        final people = _accounts.profiles.entries
            .where((entry) => entry.key != uid && _areFriends(uid, entry.key))
            .where(
              (entry) =>
                  '${entry.value['display_name']} ${entry.value['username']}'
                      .toLowerCase()
                      .contains(query),
            )
            .map((entry) => entry.value)
            .toList();
        if (path.last == 'preview') {
          return reply({
            'items': people.take(3).toList(),
            'total': people.length,
          });
        }
        return reply(path.last == 'search' ? offsetPage(people, uri) : people);
      case (
            'GET' || 'PUT' || 'PATCH' || 'DELETE',
            ['users', final uid, 'friends', final other],
          )
          when uid == userId &&
              uid != other &&
              _accounts.profiles.containsKey(other):
        return _friendship(method, uid, other, data);
      case ('GET', ['users', final uid, 'notifications']) when uid == userId:
        final items = _notifications[uid] ?? [];
        return reply(offsetPage(items, uri));
      case ('PUT', ['users', final uid, 'notifications', final id, 'read'])
          when uid == userId:
        final items = _notifications[uid] ?? [];
        for (final item in items) {
          if (item['id'] == id) {
            item['read_at'] ??= DateTime.now().toUtc().toIso8601String();
            return reply(item);
          }
        }
        return missing();
      case ('GET', ['users', final uid, 'invitations']) when uid == userId:
        final items = <Json>[
          for (final invitation in _invitations.values)
            if (invitation['invitee_user_id'] == uid &&
                invitation['status'] == 'PENDING' &&
                events[invitation['event_id']]?['status'] == 'PUBLISHED')
              {
                'invitation': invitation,
                'event': eventFor(invitation['event_id'] as String, uid),
              },
        ];
        return reply(offsetPage(items, uri));
      case ('GET', ['events', final id, 'invitations'])
          when _isOrganizer(id, userId) &&
              uri.queryParameters['actor_id'] == userId:
        return reply(
          offsetPage(
            _invitations.values
                .where((item) => item['event_id'] == id)
                .toList(),
            uri,
          ),
        );
      case ('POST', ['events', final id, 'invitations'])
          when userId != null &&
              _isOrganizer(id, userId) &&
              data['actor_id'] == userId:
        return _invite(id, userId, data);
      case ('PATCH' || 'DELETE', ['invitations', final id]) when userId != null:
        return _changeInvitation(method, id, userId, data, uri);
      default:
        return null;
    }
  }

  MockResponse _friendship(String method, String uid, String other, Json data) {
    final key = _pair(uid, other);
    final existing = _friends[key];
    final status = existing?['status'];
    switch (method) {
      case 'GET':
        return reply(existing);
      case 'PUT':
        if (status == 'PENDING' || status == 'ACCEPTED') return _conflict();
        final record = {'status': 'PENDING', 'requested_by_user_id': uid};
        _friends[key] = record;
        return reply(record);
      case 'PATCH':
        if (status != 'PENDING' || existing!['requested_by_user_id'] != other) {
          return _conflict();
        }
        existing['status'] = data['accept'] == true ? 'ACCEPTED' : 'DECLINED';
        return reply(existing);
      case 'DELETE':
        if (status != 'ACCEPTED' &&
            (status != 'PENDING' || existing!['requested_by_user_id'] != uid)) {
          return _conflict();
        }
        existing!['status'] = 'REMOVED';
        return reply(null, 204);
      default:
        return missing();
    }
  }

  MockResponse _invite(String id, String userId, Json data) {
    final recipient = data['invitee_id'] as String;
    if (recipient == userId ||
        _participation[id]?[recipient] != null ||
        !_areFriends(recipient, userId) ||
        events[id]!['status'] != 'PUBLISHED') {
      return _conflict();
    }
    for (final item in _invitations.values) {
      if (item['event_id'] == id && item['invitee_user_id'] == recipient) {
        if (item['status'] == 'PENDING') return reply(item);
        if (item['status'] == 'ACCEPTED') return _conflict();
      }
    }
    final key = 'invite-${_invitations.length + 1}';
    final item = <String, dynamic>{
      'id': key,
      'event_id': id,
      'occurrence_id': events[id]!['occurrence_id'],
      'invitee_user_id': recipient,
      'inviter_user_id': userId,
      'invitee_name': _accounts.profiles[recipient]?['display_name'],
      'status': 'PENDING',
    };
    _invitations[key] = item;
    return reply(item, 201);
  }

  MockResponse _changeInvitation(
    String method,
    String id,
    String userId,
    Json data,
    Uri uri,
  ) {
    final item = _invitations[id];
    if (item == null) return missing();
    final eventId = item['event_id'] as String;
    if (method == 'DELETE') {
      if (!_isOrganizer(eventId, userId) ||
          uri.queryParameters['actor_id'] != userId) {
        return missing();
      }
      if (item['status'] == 'REVOKED') return reply(item);
      if (item['status'] != 'PENDING') return _conflict();
      item['status'] = 'REVOKED';
    } else {
      if (item['invitee_user_id'] != userId || data['user_id'] != userId) {
        return missing();
      }
      if (events[eventId]?['status'] != 'PUBLISHED') return _conflict();
      final accept = data['accept'] == true;
      final target = accept ? 'ACCEPTED' : 'DECLINED';
      if (item['status'] == target) return reply(item);
      if (item['status'] != 'PENDING') return _conflict();
      if (accept) {
        final people = _participation.putIfAbsent(eventId, () => {});
        final capacity = events[eventId]?['capacity'] as int?;
        if (people[userId] == 'REJECTED' ||
            (people[userId] != 'GOING' &&
                capacity != null &&
                people.values.where(_occupiesPlace).length >= capacity)) {
          return _conflict();
        }
        people[userId] = 'GOING';
      }
      item['status'] = target;
    }
    return reply(item);
  }
}

MockResponse _conflict() =>
    reply({'detail': 'Действие недоступно в текущем состоянии.'}, 409);
