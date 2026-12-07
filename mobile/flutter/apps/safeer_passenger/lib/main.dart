import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:safeer_core/safeer_core.dart';

import 'src/app.dart';

/// Safeer Passenger entry point (D74). Debug builds use labelled demo data unless
/// --dart-define=SAFEER_DATA=live is given; release builds use the live site.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await prepareSafeerFormats();
  final config = SafeerConfig.fromEnvironment();
  final store = DeviceStore();
  final settings = AppSettings(store);
  await settings.load();
  // D128: crash reports, only in release builds made with the private Firebase file.
  final crashes = CrashReports(store);
  await crashes.start(app: 'passenger');
  settings.crashReports = crashes;
  // D126: offered inside the app when the website publishes a newer version (release builds only).
  if (!config.demo &&
      defaultTargetPlatform == TargetPlatform.android &&
      !const bool.fromEnvironment('SAFEER_STORE')) {
    settings.updater = AppUpdater(
      flavor: 'booking',
      versionCode: passengerVersionCode,
      origin: config.origin,
    );
  }
  final trips = TripStore(store);
  final PassengerRepository repository;
  if (config.demo) {
    final demo = DemoPassengerRepository(remember: trips);
    await demo.seed(trips);
    repository = demo;
  } else {
    repository = LivePassengerRepository(SafeerApi(origin: config.origin));
  }
  runApp(
    PassengerApp(
      repository: repository,
      trips: trips,
      settings: settings,
      config: config,
    ),
  );
}
