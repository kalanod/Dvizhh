import 'dart:convert';
import 'dart:math' as math;

import 'package:dvizzh_app/core/network/api_client.dart';

import 'mock_api_adapter.dart';

const mockCulture = {
  'id': 'category-culture',
  'name': 'Досуг',
  'color': '#7166C1',
};
const mockMeetings = {
  'id': 'category-meetings',
  'name': 'Общение',
  'color': '#357A52',
};
const mockTags = [
  {'id': 'culture', 'name': 'Культура', 'category': mockCulture},
  {'id': 'meetings', 'name': 'Встречи', 'category': mockMeetings},
];

MockResponse mockDiscovery(
  Json data,
  Iterable<Json> events, {
  bool clusterEvents = false,
  bool points = false,
}) {
  final filters = data['filters'] as Json? ?? {};
  final query = (filters['q'] as String? ?? '').toLowerCase();
  final bounds = data['viewport'] as Json?;
  final origin = data['origin'] as Json?;
  final from = filters['date_from'] as String?;
  final to = filters['date_to'] as String?;

  bool past(Json event) =>
      event['status'] == 'COMPLETED' ||
      DateTime.parse((event['ends_at'] ?? event['starts_at']) as String)
          .isBefore(DateTime.now());
  final items = events.where((event) {
    if (filters['occurrence_id'] != null &&
        filters['occurrence_id'] != event['occurrence_id']) {
      return false;
    }
    final period = filters['period'] ?? 'current';
    if (period != 'all' && past(event) != (period == 'past')) return false;
    if (event['status'] != 'PUBLISHED' && event['status'] != 'COMPLETED') {
      return false;
    }
    final text = '${event['title']} ${event['description']}'.toLowerCase();
    final date = (event['starts_at'] as String).substring(0, 10);
    final place = event['location'] as Json?;
    final latitude = double.tryParse(place?['latitude'].toString() ?? '');
    final longitude = double.tryParse(place?['longitude'].toString() ?? '');
    final tag = filters['tag_id'];
    final capacity = event['capacity'] as int?;
    return text.contains(query) &&
        (tag == null ||
            (event['tags'] as List).cast<Json>().any(
              (item) => item['id'] == tag,
            )) &&
        (filters['free_only'] != true || event['price_type'] == 'FREE') &&
        (filters['available_only'] != true ||
            capacity == null ||
            (event['participants_count'] as int) < capacity) &&
        (from == null || date.compareTo(from) >= 0) &&
        (to == null || date.compareTo(to) <= 0) &&
        (bounds == null || _inBounds(bounds, latitude, longitude));
  }).toList();

  switch (data['sort']) {
    case 'title':
      items.sort(
        (a, b) => (a['title'] as String).compareTo(b['title'] as String),
      );
    case 'start':
      items.sort(
        (a, b) =>
            (a['starts_at'] as String).compareTo(b['starts_at'] as String),
      );
    case 'distance' when origin != null:
      items.sort(
        (a, b) => _distance(a, origin).compareTo(_distance(b, origin)),
      );
  }

  if (points) {
    final points = [
      for (final (rank, event) in items.indexed)
        if (event['location'] case final Json location)
          {
            'event': event,
            'latitude': double.parse(location['latitude'].toString()),
            'longitude': double.parse(location['longitude'].toString()),
            'border_color':
                ((event['tags'] as List).cast<Json>().firstOrNull?['category']
                    as Json?)?['color'],
            'shape': 'circle',
            'is_past': past(event),
            'rank': [0, rank, event['starts_at'], event['id']],
          },
    ];
    final revision = jsonEncode(points).hashCode.toString();
    final unchanged = data['revision'] == revision;
    return reply({
      'items': unchanged ? [] : points,
      'unchanged': unchanged,
      'revision': revision,
      'next_cursor': null,
    });
  }

  const clusterToken = 'test-cluster';
  const clusteredIds = {'event-1', 'event-2'};
  final markers = <Json>[
    if (bounds != null && data['include_map'] == true)
      for (final event in items)
        if (event['location'] case final Json location)
          {
            'id': event['id'],
            'event_id': event['id'],
            'title': event['title'],
            'latitude': double.parse(location['latitude'].toString()),
            'longitude': double.parse(location['longitude'].toString()),
            'count': 1,
            'selection_token': null,
          },
  ];
  final group = markers.where((marker) => clusteredIds.contains(marker['id']));
  if (clusterEvents && group.length == 2) {
    final first = group.first;
    markers.removeWhere((marker) => clusteredIds.contains(marker['id']));
    markers.add({
      'id': clusterToken,
      'latitude': first['latitude'],
      'longitude': first['longitude'],
      'count': 2,
      'selection_token': clusterToken,
    });
  }
  final feed = clusterEvents && data['selection_token'] == clusterToken
      ? items.where((event) => clusteredIds.contains(event['id'])).toList()
      : items;
  final start = int.tryParse(data['cursor']?.toString() ?? '') ?? 0;
  final limit = data['limit'] as int? ?? 20;
  final page = feed.skip(start).take(limit).toList();
  return reply({
    'as_of': DateTime.now().toUtc().toIso8601String(),
    'map': bounds != null && data['include_map'] == true
        ? {
            'items': markers,
            'total_events': markers.fold<int>(
              0,
              (total, marker) => total + (marker['count'] as int),
            ),
          }
        : null,
    'feed': {
      'items': page,
      'total_events': feed.length,
      'next_cursor': start + page.length < feed.length
          ? '${start + page.length}'
          : null,
    },
  });
}

bool _inBounds(Json bounds, double? latitude, double? longitude) {
  if (latitude == null || longitude == null) return false;
  final west = bounds['west'] as num;
  final east = bounds['east'] as num;
  final inLongitude = west <= east
      ? longitude >= west && longitude <= east
      : longitude >= west || longitude <= east;
  return inLongitude &&
      latitude >= (bounds['south'] as num) &&
      latitude <= (bounds['north'] as num);
}

double _distance(Json event, Json origin) {
  final place = event['location'] as Json?;
  final lat = double.tryParse(place?['latitude'].toString() ?? '');
  final lon = double.tryParse(place?['longitude'].toString() ?? '');
  if (lat == null || lon == null) return double.infinity;
  final latitude = origin['latitude'] as num;
  final longitude = origin['longitude'] as num;
  return math.pow(lat - latitude, 2).toDouble() +
      math.pow(lon - longitude, 2).toDouble();
}
