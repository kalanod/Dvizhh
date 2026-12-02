import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_provider.dart';
import '../domain/event_repository.dart';

typedef GeoPoint = ({double latitude, double longitude});
typedef DiscoveryOptions = ({
  EventQuery query,
  MapViewport? viewport,
  GeoPoint? origin,
  String? selectionToken,
});

final discoveryOptionsProvider =
    NotifierProvider<DiscoveryOptionsController, DiscoveryOptions>(
      DiscoveryOptionsController.new,
    );

class DiscoveryOptionsController extends Notifier<DiscoveryOptions> {
  @override
  DiscoveryOptions build() {
    ref.listen(sessionProvider.select((session) => session.value?.id), (_, _) {
      clearCluster();
    });
    return (
      query: defaultEventQuery,
      viewport: null,
      origin: null,
      selectionToken: null,
    );
  }

  bool clearCluster() {
    if (state.selectionToken == null) return false;
    state = (
      query: state.query,
      viewport: state.viewport,
      origin: state.origin,
      selectionToken: null,
    );
    return true;
  }

  void setQuery(EventQuery query) {
    state = (
      query: query,
      viewport: state.viewport,
      origin: state.origin,
      selectionToken: null,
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
      query: state.query,
      viewport: viewport,
      origin: state.origin,
      selectionToken: null,
    );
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
      selectionToken: null,
    );
  }

  void selectCluster(String token) {
    state = (
      query: state.query,
      viewport: state.viewport,
      origin: state.origin,
      selectionToken: token,
    );
  }
}
