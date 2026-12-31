import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_provider.dart';
import '../domain/event_repository.dart';

typedef GeoPoint = ({double latitude, double longitude});

class MapFocus {
  const MapFocus(this.target, this.title);
  final OccurrenceTarget target;
  final String title;
}

typedef DiscoveryOptions = ({
  MapFocus? focus,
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
  DiscoveryOptions build() {
    ref.watch(sessionProvider.select((session) => session.value?.id));
    return (
      query: defaultEventQuery,
      viewport: null,
      origin: null,
      focus: null,
    );
  }

  void focus(MapFocus? focus) {
    state = (
      query: state.query,
      viewport: state.viewport,
      origin: state.origin,
      focus: focus,
    );
  }

  void setQuery(EventQuery query) {
    state = (
      focus: null,
      query: query,
      viewport: state.viewport,
      origin: state.origin,
    );
  }

  void move(MapViewport viewport) {
    if (state.viewport == viewport ||
        viewport.west == viewport.east ||
        viewport.south >= viewport.north ||
        (viewport.west == 180 && viewport.east == -180)) {
      return;
    }
    state = (
      focus: state.focus,
      query: state.query,
      viewport: viewport,
      origin: state.origin,
    );
  }

  void setOrigin(GeoPoint point) {
    state = (
      focus: null,
      query: (
        scope: state.query.scope,
        text: state.query.text,
        tagId: state.query.tagId,
        dateFrom: state.query.dateFrom,
        dateTo: state.query.dateTo,
        availableOnly: state.query.availableOnly,
        sort: 'distance',
      ),
      viewport: state.viewport,
      origin: point,
    );
  }
}
