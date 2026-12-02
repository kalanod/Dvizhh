import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final appConfigProvider = Provider<AppConfig>((ref) {
  return const AppConfig(
    apiOrigin: String.fromEnvironment(
      'API_ORIGIN',
      defaultValue: 'https://dvizzh.space',
    ),
    tileUrl: String.fromEnvironment(
      'MAP_TILE_URL',
      defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    ),
    tileAttribution: String.fromEnvironment(
      'MAP_ATTRIBUTION',
      defaultValue: 'OpenStreetMap contributors',
    ),
    tileAttributionUrl: String.fromEnvironment(
      'MAP_ATTRIBUTION_URL',
      defaultValue: 'https://www.openstreetmap.org/copyright',
    ),
    mapkitApiKey: String.fromEnvironment('MAPKIT_API_KEY'),
  );
});

class AppConfig {
  const AppConfig({
    required this.apiOrigin,
    this.tileUrl = '',
    this.tileAttribution = '',
    this.tileAttributionUrl = '',
    this.mapkitApiKey = '',
  });

  final String apiOrigin;
  final String tileUrl;
  final String tileAttribution;
  final String tileAttributionUrl;
  final String mapkitApiKey;

  Uri get origin {
    final uri = Uri.tryParse(apiOrigin);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        (uri.scheme != 'https' && (kReleaseMode || uri.scheme != 'http'))) {
      throw const FormatException('Укажите адрес API в API_ORIGIN.');
    }
    return uri.replace(path: '');
  }
}
