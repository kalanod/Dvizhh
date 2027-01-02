import 'dart:convert';
import 'dart:typed_data';

import 'package:dvizzh_app/core/network/api_client.dart';

import 'mock_api_adapter.dart';
import 'mock_accounts.dart';
import 'mock_discovery.dart';

part 'mock_event_writes.dart';
part 'mock_social.dart';

class MockServer {
  MockServer({this.clusterEvents = false})
    : events = {
        for (final (index, title) in [
          'Городская прогулка по набережным',
          'Вечер настольных игр',
          'Книжный клуб',
          'Фотовыставка в центре города',
        ].indexed)
          'event-${index + 1}': _event(index, title),
      };

  final Map<String, Json> events;
  final bool clusterEvents;
  final _accounts = MockAccounts();
  final _favorites = <String, Set<String>>{};
  final _dismissed = <String, Set<String>>{};
  final _participation = <String, Map<String, String>>{};
  final _media = <String, Uint8List>{};
  final _notifications = <String, List<Json>>{};
  final _invitations = <String, Json>{};
  final _friends = <_FriendPair, Json>{
    (low: 'demo-user', high: 'friend'): {
      'status': 'ACCEPTED',
      'requested_by_user_id': 'demo-user',
    },
    (low: 'alternate', high: 'demo-user'): {
      'status': 'PENDING',
      'requested_by_user_id': 'alternate',
    },
  };

  MockResponse handle(
    String method,
    Uri uri,
    Object? body,
    Map<String, dynamic> headers,
  ) {
    if (!uri.path.startsWith('/api/')) return missing();
    final path = uri.pathSegments.skip(1).toList();
    final data = jsonBody(body);
    final userId = _accounts.userId(headers);
    final isFlutter = headers['X-Dvizh-Client'] == 'flutter';
    if (isFlutter &&
        path.length >= 2 &&
        path.first == 'events' &&
        events[path[1]]?['participation_type'] == 'PRIVATE' &&
        !_isOrganizer(path[1], userId)) {
      return missing();
    }
    if (headers.containsKey('authorization') && userId == null) {
      return reply({'detail': 'Сессия истекла.'}, 401);
    }
    final accountResponse = _accounts.handle(method, path, data, headers);
    if (accountResponse != null) return accountResponse;
    final eventResponse = _writeEvent(method, path, data, uri, userId);
    if (eventResponse != null) return eventResponse;
    final mediaResponse = _handleMedia(method, path, body, userId, uri);
    if (mediaResponse != null) return mediaResponse;
    final socialResponse = _handleSocial(method, path, data, uri, userId);
    if (socialResponse != null) return socialResponse;
    switch ((method, path)) {
      case ('GET', ['events', 'participation-types']):
        return reply([
          {
            'id': 'OPEN',
            'name': 'Открытое',
            'description': 'Любой может присоединиться сразу.',
          },
          {
            'id': 'REQUEST',
            'name': 'По заявке',
            'description': 'Заявку рассматривает организатор.',
          },
          {
            'id': 'FRIENDS',
            'name': 'Для друзей',
            'description': 'Друзья организатора могут присоединиться сразу.',
          },
          if (!isFlutter)
            {
              'id': 'PRIVATE',
              'name': 'Частное',
              'description': 'Вход по ссылке.',
            },
        ]);
      case ('POST', ['events', final id, 'participants'])
          when userId != null &&
              data['user_id'] == userId &&
              events.containsKey(id):
        final requiresApproval = events[id]!['participation_type'] == 'REQUEST';
        final people = _participation.putIfAbsent(id, () => {});
        final previous = people[userId];
        final capacity = events[id]!['capacity'] as int?;
        if (events[id]!['status'] != 'PUBLISHED' ||
            _isOrganizer(id, userId) ||
            (previous != null &&
                previous != 'REQUESTED' &&
                previous != 'GOING') ||
            _pendingInvitation(id, userId) != null ||
            (!requiresApproval &&
                previous != 'GOING' &&
                capacity != null &&
                people.values.where(_occupiesPlace).length >= capacity)) {
          return _conflict();
        }
        if (previous != 'REQUESTED' && previous != 'GOING') {
          people[userId] = requiresApproval ? 'REQUESTED' : 'GOING';
        }
        return reply(participant(userId, people[userId]!));
      case ('DELETE', ['events', final id, 'participants', final uid])
          when uid == userId:
        final current = _participation[id]?[uid];
        if (current != 'GOING' && current != 'REQUESTED') return _conflict();
        _participation[id]?.remove(uid);
        return reply(null, 204);
      case ('GET', ['users', final uid, 'events' || 'calendar' || 'drafts'])
          when uid == userId:
        final resource = path.last;
        final kind = uri.queryParameters['kind'];
        final ids = events.keys.where((id) {
          final event = events[id]!;
          if (isFlutter &&
              event['participation_type'] == 'PRIVATE' &&
              !_isOrganizer(id, userId)) {
            return false;
          }
          final status = _participation[id]?[uid];
          final organizer = (event['organizer'] as Json?)?['id'];
          return switch ((resource, kind)) {
            ('drafts', _) => event['status'] == 'DRAFT' && organizer == uid,
            ('calendar', _) => _occupiesPlace(status),
            (_, 'organized') => organizer == uid && event['status'] != 'DRAFT',
            (_, 'participating') => _occupiesPlace(status),
            (_, 'requested') => status == 'REQUESTED',
            _ => false,
          };
        });
        final items = ids.map((id) => eventFor(id, uid)).toList();
        return reply(resource == 'calendar' ? items : personalPage(items, uri));
      case ('GET', ['users', final uid, 'favorites']) when uid == userId:
        final items = (_favorites[uid] ?? <String>{})
            .where(
              (id) =>
                  events.containsKey(id) &&
                  (!isFlutter ||
                      events[id]!['participation_type'] != 'PRIVATE' ||
                      _isOrganizer(id, userId)),
            )
            .map((id) => eventFor(id, uid))
            .toList();
        return reply(personalPage(items, uri));
      case ('PUT' || 'DELETE', ['users', final uid, 'favorites', final id])
          when uid == userId && events.containsKey(id):
        final favorites = _favorites.putIfAbsent(uid, () => {});
        if (method == 'PUT') {
          favorites.add(id);
          _dismissed[uid]?.remove(id);
        } else {
          favorites.remove(id);
        }
        return reply(eventFor(id, uid));
      case ('PUT' || 'DELETE', ['users', final uid, 'dismissed', final id])
          when uid == userId && events.containsKey(id):
        final dismissed = _dismissed.putIfAbsent(uid, () => {});
        if (method == 'PUT') {
          dismissed.add(id);
          _favorites[uid]?.remove(id);
        } else {
          dismissed.remove(id);
        }
        return reply(eventFor(id, uid));
      default:
        break;
    }
    if (path case ['events', final id]
        when method == 'GET' && events.containsKey(id)) {
      if (events[id]!['status'] == 'DRAFT' && !_isOrganizer(id, userId)) {
        return missing();
      }
      return reply(eventFor(id, userId));
    }
    final points = uri.path == '/api/events/discovery/cell';
    if (method == 'POST' && (uri.path == '/api/events/discovery' || points)) {
      return mockDiscovery(
        data,
        events.keys
            .where((id) {
              if (_isOrganizer(id, userId)) return true;
              if (_dismissed[userId]?.contains(id) == true) return false;
              final event = events[id]!;
              return switch (event['participation_type']) {
                'OPEN' || 'REQUEST' => true,
                'PRIVATE' =>
                  !isFlutter && _occupiesPlace(_participation[id]?[userId]),
                _ => false,
              };
            })
            .map((id) {
              final event = eventFor(id, userId);
              if (points && id == 'event-2') {
                event['cover_url'] = '/api/media/demo/content';
              }
              if (points && clusterEvents && id == 'event-3') {
                return {
                  ...event,
                  'location': {
                    ...event['location'] as Json,
                    'longitude': '30.34',
                  },
                };
              }
              return event;
            }),
        clusterEvents: clusterEvents,
        points: points,
      );
    }
    if (method == 'GET' && uri.path == '/api/tags') {
      return reply([
        {
          ...mockCulture,
          'tags': [mockTags[0]],
        },
        {
          ...mockMeetings,
          'tags': [mockTags[1]],
        },
      ]);
    }
    if (path case ['media', 'demo', 'content'] when method == 'GET') {
      return reply(base64Decode(_demoImage));
    }
    return missing();
  }

  Json? _pendingInvitation(String id, String userId) => _invitations.values
      .where(
        (item) =>
            item['event_id'] == id &&
            item['invitee_user_id'] == userId &&
            item['status'] == 'PENDING',
      )
      .firstOrNull;

  Json _personalParticipation(String id, String userId) {
    final invitation = _pendingInvitation(id, userId);
    final status =
        _participation[id]?[userId] ?? (invitation == null ? null : 'INVITED');
    return {
      'participation_status': status,
      'invitation_id': invitation?['id'],
      'available_actions':
          _isOrganizer(id, userId) || events[id]!['status'] != 'PUBLISHED'
          ? <String>[]
          : switch (status) {
              'INVITED' => ['ACCEPT_INVITATION', 'DECLINE_INVITATION'],
              'REQUESTED' => ['WITHDRAW'],
              'GOING' => ['LEAVE'],
              null => [
                events[id]!['participation_type'] == 'REQUEST'
                    ? 'REQUEST'
                    : 'JOIN',
              ],
              _ => <String>[],
            },
    };
  }

  Json eventFor(String id, String? userId) => {
    ...events[id]!,
    'participants_count':
        _participation[id]?.values.where(_occupiesPlace).length ?? 0,
    'personal_state': userId == null
        ? null
        : {
            'is_favorite': _favorites[userId]?.contains(id) ?? false,
            'is_dismissed': _dismissed[userId]?.contains(id) ?? false,
            ..._personalParticipation(id, userId),
          },
  };

  Json participant(String id, String status) => {
    'user': _accounts.profiles[id],
    'status': status,
  };

  void _notifyEventChanged(String id, String actorId, String kind) {
    if (events[id]!['status'] == 'DRAFT') return;
    final users = {
      ...?_participation[id]?.keys,
      for (final item in _invitations.values)
        if (item['event_id'] == id && item['status'] == 'PENDING')
          item['invitee_user_id'] as String,
      for (final entry in _favorites.entries)
        if (entry.value.contains(id)) entry.key,
    }..remove(actorId);
    for (final uid in users) {
      final items = _notifications.putIfAbsent(uid, () => []);
      items.insert(0, {
        'id': 'notification-${items.length + 1}',
        'event_id': id,
        'actor_id': actorId,
        'kind': kind,
        'payload': {'title': events[id]!['title']},
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'read_at': null,
      });
    }
  }

  List<Json> personalPage(List<Json> events, Uri uri) {
    if (uri.queryParameters['sort'] == 'start_desc') {
      events.sort((left, right) {
        final startsAt = DateTime.parse(right['starts_at'] as String)
            .compareTo(DateTime.parse(left['starts_at'] as String));
        return startsAt != 0
            ? startsAt
            : (left['id'] as String).compareTo(right['id'] as String);
      });
    }
    return offsetPage(events, uri);
  }

  List<T> offsetPage<T>(List<T> items, Uri uri) => items
      .skip(int.tryParse(uri.queryParameters['offset'] ?? '') ?? 0)
      .take(int.tryParse(uri.queryParameters['limit'] ?? '') ?? 20)
      .toList();
}

Json _event(int index, String title) {
  final id = index + 1;
  final start = DateTime.now().toUtc().add(Duration(days: index + 1));
  return {
    'id': 'event-$id',
    'occurrence_id': 'occurrence-$id',
    'title': title,
    'description': 'Встречаемся в Санкт-Петербурге. Подробности и время сбора указаны в карточке.',
    'starts_at': start.toIso8601String(),
    'ends_at': start.add(const Duration(hours: 2)).toIso8601String(),
    'timezone': 'Europe/Moscow',
    'is_all_day': false,
    'format': 'OFFLINE',
    'location': {
      'name': null,
      'city': 'Санкт-Петербург',
      'address_line': [
        'Дворцовая площадь',
        'Гороховая, 40',
        'Невский проспект, 28',
        'Исаакиевская площадь',
      ][index],
      'latitude': '${59.94 - index * 0.003}',
      'longitude': '${30.31 + index * 0.006}',
    },
    'tags': [mockTags[index.isEven ? 0 : 1]],
    'price_type': 'FREE',
    'price': '0.00',
    'currency': 'RUB',
    'status': 'PUBLISHED',
    'participation_type': index.isEven ? 'OPEN' : 'REQUEST',
    'participants_count': 0,
    'organizer': {'id': 'friend', 'display_name': 'Мария', 'username': 'maria'},
    'personal_state': null,
  };
}

const _demoImage =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPwCFgDAAIoAUXRYJs5AAAAAElFTkSuQmCC';

bool _occupiesPlace(String? status) =>
    status == 'GOING' || status == 'ATTENDED';
