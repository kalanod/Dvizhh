import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/event_repository.dart';

typedef GeoPoint = ({double latitude, double longitude});
typedef DiscoveryOptions = ({
  EventQuery query,
  MapViewport? viewport,
  GeoPoint? origin,
});

final discoveryOptionsProvider =
    NotifierProvider<DiscoveryOptionsController, DiscoveryOptions>(
      DiscoveryOptionsController.new,
    );

class DiscoveryOptionsController extends Notifier<DiscoveryOptions> {
  @override
  DiscoveryOptions build() =>
      (query: defaultEventQuery, viewport: null, origin: null);

  void setQuery(EventQuery query) {
    state = (query: query, viewport: state.viewport, origin: state.origin);
  }

  void move(MapViewport viewport) {
    if (state.viewport == viewport ||
        viewport.west == viewport.east ||
        viewport.south >= viewport.north ||
        (viewport.west == 180 && viewport.east == -180)) {
      return;
    }
    state = (query: state.query, viewport: viewport, origin: state.origin);
  }

  void setOrigin(GeoPoint point) {
    state = (
      query: (
        text: state.query.text,
        tagId: state.query.tagId,
        dateFrom: state.query.dateFrom,
        dateTo: state.query.dateTo,
        availableOnly: state.query.availableOnly,
        freeOnly: state.query.freeOnly,
        sort: 'distance',
      ),
      viewport: state.viewport,
      origin: point,
    );
  }
}
