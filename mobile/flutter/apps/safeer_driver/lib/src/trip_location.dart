import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:safeer_core/safeer_core.dart';

/// Android's visible location foreground service is started only by an on-screen driver action.
class TripLocation extends ChangeNotifier {
  TripLocation(this.repository);
  final LiveDriverRepository repository;
  static const _platform = MethodChannel('safeer/location');
  StreamSubscription<Position>? _positions;
  Timer? _timer;
  DriverTrip? _trip;
  Position? _latest;
  bool _sending = false;
  bool _starting = false;
  int _generation = 0;

  bool sharing(String tripId) => _trip?.id == tripId;

  Future<bool> start(DriverTrip trip, {required bool arabic}) async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    if (_starting || (!android && !ios)) {
      return false;
    }
    _starting = true;
    final generation = ++_generation;
    try {
      if (android &&
          await _platform.invokeMethod<bool>('notificationPermission') !=
              true) {
        return false;
      }
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return false;
      }
      if (generation != _generation) return false;
      await _stopStream();
      if (generation != _generation) return false;
      _trip = trip;
      _positions =
          Geolocator.getPositionStream(
            locationSettings: android
                ? AndroidSettings(
                    accuracy: LocationAccuracy.high,
                    intervalDuration: const Duration(seconds: 15),
                    foregroundNotificationConfig: ForegroundNotificationConfig(
                      notificationTitle: arabic
                          ? 'مشاركة موقع الحافلة'
                          : 'Sharing bus location',
                      notificationText: arabic
                          ? 'يرى مالك الشركة الموقع أثناء هذه الرحلة'
                          : 'Your company owner can see the bus location during this trip',
                    ),
                  )
                : AppleSettings(
                    accuracy: LocationAccuracy.high,
                    activityType: ActivityType.automotiveNavigation,
                    distanceFilter: 25,
                    allowBackgroundLocationUpdates: false,
                  ),
          ).listen(
            (position) {
              _latest = position;
              unawaited(sendLatest());
            },
            onError: (Object error) => unawaited(stop()),
            onDone: () => unawaited(stop()),
          );
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => sendLatest());
      notifyListeners();
      return true;
    } catch (_) {
      await stop();
      return false;
    } finally {
      _starting = false;
    }
  }

  Future<void> sendLatest() async {
    final trip = _trip, position = _latest;
    if (trip == null || position == null || _sending) return;
    if (DateTime.now().difference(position.timestamp) >
        const Duration(minutes: 2)) {
      _latest = null;
      return;
    }
    _sending = true;
    try {
      await repository.shareLocation(
        trip,
        position.latitude,
        position.longitude,
      );
      if (identical(_latest, position)) _latest = null;
    } on NetworkException {
      // Keep only the latest point in memory while disconnected.
    } on ApiException catch (error) {
      if (_trip == trip && (error.status == 401 || error.status == 403)) {
        await stop();
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> _stopStream() async {
    _timer?.cancel();
    _timer = null;
    final positions = _positions;
    _positions = null;
    _trip = null;
    _latest = null;
    await positions?.cancel();
  }

  Future<void> stop() async {
    _generation++;
    await _stopStream();
    notifyListeners();
  }
}
