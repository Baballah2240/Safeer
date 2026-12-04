import 'dart:convert';
import 'dart:math';

import 'package:safeer_core/safeer_core.dart';

class JourneyAction {
  JourneyAction(this.kind, this.at, {this.stop, this.note, String? id})
    : id = id ?? _uuid();

  final String id, kind;
  final DateTime at;
  final int? stop;
  final String? note;

  static String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'at': at.toUtc().toIso8601String(),
    'stop': stop,
    'note': note,
  };

  factory JourneyAction.fromJson(Map<String, dynamic> json) => JourneyAction(
    json['kind'] as String,
    DateTime.parse(json['at'] as String),
    stop: json['stop'] as int?,
    note: json['note'] as String?,
    id: json['id'] as String,
  );

  Future<void> send(DriverRepository repository, DriverTrip trip) {
    if (stop != null) return repository.reachStop(trip, stop!);
    if (note != null) return repository.reportIncident(trip, kind, note!, id);
    return repository.journeyEvent(trip, kind);
  }
}

/// One ordered queue per driver and trip. Acknowledgements are removed only after storage succeeds.
class JourneyOutbox {
  JourneyOutbox(this.store, String account, DriverTrip trip)
    : key =
          'safeer.driver.journey.${Uri.encodeComponent(account)}.${trip.companyId}.${trip.id}';

  final KeyValueStore store;
  final String key;
  List<JourneyAction> actions = const [];
  Future<void>? _loading;

  Future<void> load() => _loading ??= _restore();

  Future<void> _restore() async {
    final raw = await store.read(key);
    if (raw == null) return;
    final values = jsonDecode(raw) as List;
    actions = List.unmodifiable(
      values.map(
        (item) =>
            JourneyAction.fromJson(Map<String, dynamic>.from(item as Map)),
      ),
    );
  }

  Future<void> replace(List<JourneyAction> next) async {
    if (next.isEmpty) {
      await store.delete(key);
    } else {
      await store.write(
        key,
        jsonEncode(next.map((action) => action.toJson()).toList()),
      );
    }
    actions = List.unmodifiable(next);
  }
}
