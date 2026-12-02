import 'package:geolocator/geolocator.dart';

Future<({double latitude, double longitude})> currentLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const FormatException('Включите геолокацию в настройках устройства.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.whileInUse &&
      permission != LocationPermission.always) {
    throw const FormatException('Разрешите геолокацию для приложения.');
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.medium,
      timeLimit: Duration(seconds: 15),
    ),
  );
  return (latitude: position.latitude, longitude: position.longitude);
}
