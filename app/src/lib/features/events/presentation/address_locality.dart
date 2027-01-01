import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/device_location.dart';
import '../../auth/presentation/session_provider.dart';
import '../../profile/presentation/profile_providers.dart';
import '../domain/event.dart';
import '../domain/event_editor.dart';
import 'event_editor_providers.dart';
import 'map/map_user_location.dart';

// A single session-local result shared by all cards. Never request permissions
// or start another GPS stream just to shorten a label.
final _lookupProvider = Provider((ref) {
  ref.watch(sessionProvider.select((session) => session.value?.id));
  return _LocalityLookup(ref.watch(eventEditorProvider));
});

final addressLocalityProvider = FutureProvider.autoDispose<AddressLocality?>((
  ref,
) async {
  final viewer = ref.watch(
    sessionProvider.select((session) => session.value?.id),
  );
  if (viewer == null) return null;
  final area = ref.watch(
    mapUserLocationProvider.select((fix) {
      if (fix == null || !fix.isRecent) return null;
      final point = fix.coordinates;
      // City resolution only. Avoid precise location data and requests for every fix.
      return '${point.longitude.toStringAsFixed(2)},${point.latitude.toStringAsFixed(2)}';
    }),
  );
  final lookup = ref.watch(_lookupProvider);
  if (area != null) {
    final current = await lookup.resolve(area);
    if (current != null || !ref.mounted) return current;
  }
  final city = ref.watch(
    profileProvider(viewer).select((profile) => profile.value?.city?.trim()),
  );
  if (city == null || city.isEmpty) return null;
  final resolved = await lookup.resolve(city);
  return (city: city, country: resolved?.country);
});

class _LocalityLookup {
  _LocalityLookup(this.repository);
  final EventEditorRepository repository;
  String? _query;
  Future<AddressLocality?>? _last;

  Future<AddressLocality?> resolve(String query) {
    if (_query == query && _last != null) return _last!;
    _query = query;
    return _last = _resolve(query);
  }

  Future<AddressLocality?> _resolve(String query) async {
    try {
      final result = await repository.resolvePlace(query);
      if (result.city != null || result.country != null) {
        return (city: result.city, country: result.country);
      }
    } on Exception {
      // Address rendering must still work when geocoding is unavailable.
    }
    if (_query == query) _last = null;
    return null;
  }
}

String? displayAddress(WidgetRef ref, EventPlace? place) =>
    place?.labelFor(ref.watch(addressLocalityProvider).value);
