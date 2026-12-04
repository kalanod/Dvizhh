import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/platform/device_location.dart';

final deviceLocationSourceProvider = Provider<DeviceLocationSource>(
  (ref) => const GeolocatorDeviceLocationSource(),
);

final mapUserLocationProvider =
    NotifierProvider.autoDispose<MapUserLocation, DeviceLocationFix?>(
      MapUserLocation.new,
    );

class MapUserLocation extends Notifier<DeviceLocationFix?> {
  StreamSubscription<DeviceLocationFix?>? _subscription;
  Future<void>? _closing;
  Completer<DeviceCoordinates?>? _waiting;
  var _generation = 0;
  bool _tracking = false;

  @override
  DeviceLocationFix? build() {
    ref.onDispose(stop);
    return null;
  }

  void start() {
    _tracking = true;
    unawaited(_ensureWatching());
  }

  void stop() {
    _tracking = false;
    _closeStream();
    _complete(null);
  }

  /// The button uses the same stream as the dot and can use a recent fix
  /// while the operating system is obtaining a new one.
  Future<DeviceCoordinates?> locate() async {
    final granted = await ref
        .read(deviceLocationSourceProvider)
        .requestAccess();
    if (!ref.mounted || !_tracking) return null;
    if (granted) _closeStream();
    await _ensureWatching();
    if (!ref.mounted || !_tracking) return null;
    final recent = state;
    if (recent != null && recent.isRecent) return recent.coordinates;

    final waiting = _waiting ??= Completer<DeviceCoordinates?>();
    try {
      return await waiting.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw const FormatException(
          'Не удалось определить геопозицию. Попробуйте ещё раз.',
        ),
      );
    } finally {
      if (identical(_waiting, waiting)) _waiting = null;
    }
  }

  void _closeStream() {
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      _closing = subscription.cancel();
    }
  }

  Future<void> _ensureWatching() async {
    var closing = _closing;
    while (closing != null) {
      await closing;
      if (identical(_closing, closing)) _closing = null;
      closing = _closing;
    }
    if (!ref.mounted || !_tracking || _subscription != null) return;
    final generation = ++_generation;
    _subscription = ref
        .read(deviceLocationSourceProvider)
        .watchAuthorized()
        .listen(
          (position) {
            if (generation != _generation) return;
            if (position == null) {
              state = null;
              return;
            }
            final previous = state;
            if (!position.isRecent ||
                (previous != null &&
                    position.timestamp.isBefore(previous.timestamp))) {
              return;
            }
            state = position;
            _complete(position.coordinates);
          },
          onError: (Object error, StackTrace stack) {
            if (generation != _generation) return;
            _closeStream();
            final waiting = _waiting;
            _waiting = null;
            waiting?.completeError(error, stack);
          },
          onDone: () {
            if (generation == _generation) {
              _subscription = null;
              _complete(null);
            }
          },
        );
  }

  void _complete(DeviceCoordinates? result) {
    final waiting = _waiting;
    _waiting = null;
    waiting?.complete(result);
  }
}

/// One foreground subscription supplies either map renderer independently of
/// discovery, camera commands and event markers.
class MapUserLocationScope extends ConsumerStatefulWidget {
  const MapUserLocationScope({super.key, required this.builder});

  final Widget Function(ValueListenable<DeviceCoordinates?>) builder;

  @override
  ConsumerState<MapUserLocationScope> createState() =>
      _MapUserLocationScopeState();
}

class _MapUserLocationScopeState extends ConsumerState<MapUserLocationScope>
    with WidgetsBindingObserver {
  final _position = ValueNotifier<DeviceCoordinates?>(null);
  ProviderSubscription<DeviceLocationFix?>? _subscription;
  MapUserLocation? _tracking;
  bool _onMap = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onMap = TickerMode.valuesOf(context).enabled;
    _syncSubscription();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _syncSubscription();

  void _syncSubscription() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final foreground =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    if (!_onMap || !foreground) {
      _stopTracking();
      return;
    }
    if (_subscription != null) return;
    _subscription = ref.listenManual(mapUserLocationProvider, (_, next) {
      _position.value = next?.coordinates;
    }, fireImmediately: true);
    final tracking = ref.read(mapUserLocationProvider.notifier);
    _tracking = tracking;
    tracking.start();
  }

  void _stopTracking() {
    _tracking?.stop();
    _tracking = null;
    _subscription?.close();
    _subscription = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTracking();
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_position);
}
