import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

typedef DeviceCoordinates = ({double latitude, double longitude});
typedef DeviceLocationFix = ({
  DeviceCoordinates coordinates,
  DateTime timestamp,
});

const _locationFreshness = Duration(minutes: 1);

extension LocationFreshness on DeviceLocationFix {
  bool get isRecent {
    final age = DateTime.now().difference(timestamp);
    return !age.isNegative && age <= _locationFreshness;
  }
}

abstract interface class DeviceLocationSource {
  /// Returns true if this call granted a previously missing permission.
  Future<bool> requestAccess();
  Stream<DeviceLocationFix?> watchAuthorized();
}

class GeolocatorDeviceLocationSource implements DeviceLocationSource {
  const GeolocatorDeviceLocationSource();

  @override
  Future<bool> requestAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const FormatException(
        'Включите геолокацию в настройках устройства.',
      );
    }
    var permission = await Geolocator.checkPermission();
    final mayRequest = permission == LocationPermission.denied;
    if (mayRequest) permission = await Geolocator.requestPermission();
    if (!_canRead(permission)) {
      throw const FormatException('Разрешите геолокацию для приложения.');
    }
    return mayRequest;
  }

  Future<DeviceCoordinates> locate() async {
    await requestAccess();
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 15),
      ),
    );
    return _fix(position).coordinates;
  }

  @override
  Stream<DeviceLocationFix?> watchAuthorized() async* {
    if (!await Geolocator.isLocationServiceEnabled() ||
        !_canRead(await Geolocator.checkPermission())) {
      yield null;
      return;
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      final lastKnown = await _recentSystemFix();
      if (lastKnown != null) yield lastKnown;
    }
    final LocationSettings settings =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            intervalDuration: const Duration(seconds: 2),
            maxUpdateAge: _locationFreshness,
          )
        : const LocationSettings(accuracy: LocationAccuracy.high);
    yield* Geolocator.getPositionStream(locationSettings: settings).map(_fix);
  }

  Future<DeviceLocationFix?> _recentSystemFix() async {
    try {
      final cached = await Geolocator.getLastKnownPosition().timeout(
        const Duration(milliseconds: 350),
      );
      if (cached == null) return null;
      final fix = _fix(cached);
      return fix.isRecent ? fix : null;
    } on Exception {
      return null;
    }
  }

  static bool _canRead(LocationPermission permission) =>
      permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;

  static DeviceLocationFix _fix(Position position) => (
    coordinates: (latitude: position.latitude, longitude: position.longitude),
    timestamp: position.timestamp,
  );
}

Future<DeviceCoordinates> currentLocation() =>
    const GeolocatorDeviceLocationSource().locate();
