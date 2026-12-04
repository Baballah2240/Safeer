import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:safeer_core/safeer_core.dart';

import 'journey_outbox.dart';

/// Scan handling for one assigned trip.
///
/// * The server decides every result; this class only reports it.
/// * The boarded count comes from the passenger list (tickets with a boarding record), so a
///   repeated or retried scan can never raise it.
/// * Camera reads are ignored while a scan is being processed, and the same code is ignored
///   for [cooldown] afterwards, so one ticket in front of the camera is sent once.
/// * When the server cannot be reached the scan becomes "pending verification": saved on the
///   phone, not counted, and sent again when the connection returns.
class BoardingController extends ChangeNotifier {
  BoardingController({required this.repository, required this.trip, required this.pending, this.outbox, this.onSessionLost, this.cooldown = const Duration(seconds: 3), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DriverRepository repository;
  final PendingScans pending;
  final JourneyOutbox? outbox;
  final VoidCallback? onSessionLost;
  final Duration cooldown;
  final DateTime Function() _clock;
  DriverTrip trip;

  Manifest? manifest;
  Object? loadError;
  bool loading = false, processing = false;
  ScanResult? last;

  /// Pending scans the server has since answered, newest first.
  final List<ScanResult> settled = [];
  String? _lastRaw;
  DateTime? _lastAt;
  bool _syncing = false, _disposed = false;

  int get boardedCount => manifest?.boardedCount ?? 0;
  int get expectedCount => manifest?.expectedCount ?? 0;
  List<PendingScan> get waiting => pending.forTrip(trip.id);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() async {
    loading = true;
    _notify();
    try {
      manifest = await repository.manifest(trip);
      loadError = null;
    } on ApiException catch (e) {
      loadError = e;
      if (e.status == 401) onSessionLost?.call();
    } catch (e) {
      loadError = e;
    } finally {
      loading = false;
      _notify();
    }
  }

  /// D122: record a journey step, then reload the trip. Returns the error, if any.
  Object? journeyError;
  bool journeyBusy = false, journeyBlocked = false;
  DateTime? _journeyRetryAt;
  Future<bool> journey(Future<void> Function() step) async {
    if (journeyBusy) return false;
    journeyBusy = true;
    journeyError = null;
    _notify();
    try {
      await step();
      await load();
      return true;
    } catch (e) {
      journeyError = e;
      if (e is ApiException && e.status == 401) onSessionLost?.call();
      return false;
    } finally {
      journeyBusy = false;
      _notify();
    }
  }

  int get waitingJourneyCount => outbox?.actions.length ?? 0;

  JourneyProgress? get progress {
    final current = manifest?.progress;
    if (current == null || waitingJourneyCount == 0) return current;
    final stops = [...current.stops];
    var started = current.departedAt;
    var arrived = current.arrivedAt;
    var closed = current.closedAt;
    for (final action in outbox!.actions) {
      final index = switch (action.kind) {
        'departed' => 0,
        'arrived' => current.lastIndex,
        _ => action.stop,
      };
      if (index != null) {
        final position = stops.indexWhere((stop) => stop.index == index);
        if (position >= 0) {
          final stop = stops[position];
          stops[position] = JourneyStop(index: stop.index, place: stop.place,
            plannedAt: stop.plannedAt, reachedAt: stop.reachedAt ?? action.at);
        }
      }
      if (action.kind == 'departed') started ??= action.at;
      if (action.kind == 'arrived') arrived ??= action.at;
      if (action.kind == 'closed') closed ??= action.at;
    }
    return JourneyProgress(stops: stops, departedAt: started, arrivedAt: arrived, closedAt: closed);
  }

  Future<bool> _record(JourneyAction action) async {
    final queue = outbox;
    if (queue == null) return journey(() => action.send(repository, trip));
    if (journeyBusy || journeyBlocked) return false;
    journeyBusy = true;
    try {
      await queue.load();
      await queue.replace([...queue.actions, action]);
    } catch (error) {
      journeyError = error;
      return false;
    } finally {
      journeyBusy = false;
      _notify();
    }
    await syncJourney();
    return !journeyBlocked;
  }

  Future<void> syncJourney({bool retry = false}) async {
    final queue = outbox;
    if (queue == null || journeyBusy || _disposed || (journeyBlocked && !retry)) return;
    if (_journeyRetryAt?.isAfter(_clock()) ?? false) return;
    journeyBusy = true;
    journeyBlocked = false;
    var sent = false;
    try {
      await queue.load();
      if (queue.actions.isNotEmpty && waiting.isNotEmpty) {
        await syncPending();
        if (waiting.isNotEmpty) return;
      }
      while (queue.actions.isNotEmpty && !_disposed) {
        final action = queue.actions.first;
        await action.send(repository, trip);
        await queue.replace(queue.actions.skip(1).toList());
        sent = true;
      }
      journeyError = null;
    } on NetworkException {
      journeyError = null;
    } on ApiException catch (error) {
      journeyError = error;
      journeyBlocked = error.status < 500 && error.status != 401 && error.status != 429;
      if (error.status == 429 || error.status >= 500) {
        _journeyRetryAt = _clock().add(const Duration(seconds: 30));
      }
      if (error.status == 401) onSessionLost?.call();
    } catch (error) {
      journeyError = error;
      journeyBlocked = true;
    } finally {
      if (sent && !_disposed) await load();
      journeyBusy = false;
      _notify();
    }
  }

  Future<bool> recordEvent(String event) => _record(JourneyAction(event, _clock()));
  Future<bool> reachStop(int index) => _record(JourneyAction('stop', _clock(), stop: index));
  Future<bool> reportIncident(String kind, String note) => _record(JourneyAction(kind, _clock(), note: note));


  /// A code read by the camera. Returns null when the read is suppressed.
  Future<ScanResult?> scan(String raw) async {
    if (processing) return null;
    final now = _clock();
    final value = raw.trim();
    if (value == _lastRaw && _lastAt != null && now.difference(_lastAt!) < cooldown) return null;
    _lastRaw = value;
    _lastAt = now;
    final credential = Credential.parse(value);
    if (credential == null) return _show(const ScanResult(ScanStatus.notSafeer));
    return _send(credential, board: true);
  }

  /// Lets the same ticket be read again at once (the driver pressed "Scan next").
  void resetCooldown() {
    _lastRaw = null;
    _lastAt = null;
    last = null;
    _notify();
  }

  /// A typed ticket number: checked first, boarded only when the driver confirms.
  Future<ScanResult?> check(String number) async {
    if (processing) return null;
    final credential = Credential.parse(number.trim());
    if (credential == null || !credential.isNumber) return _show(const ScanResult(ScanStatus.notSafeer));
    return _send(credential, board: false);
  }

  Future<ScanResult?> boardChecked(Credential credential) async => processing ? null : _send(credential, board: true);

  ScanResult _show(ScanResult r) {
    last = r;
    _notify();
    return r;
  }

  Future<ScanResult> _send(Credential credential, {required bool board}) async {
    processing = true;
    last = null;
    _notify();
    try {
      final r = board ? await repository.board(trip, credential) : await repository.verify(trip, credential);
      if (board) _applyBoarding(r);
      return _show(r);
    } on NetworkException {
      // A verification never becomes an offline instruction to board.
      if (!board) return _show(ScanResult(ScanStatus.failed, credential: credential));
      // Unknown boarding outcome: keep it and wait for the server before counting it.
      await pending.add(PendingScan(tripId: trip.id, companyId: trip.companyId, credential: credential, scannedAt: _clock()));
      return _show(ScanResult(ScanStatus.pending, credential: credential, ticket: credential.ticketNumber));
    } on ApiException catch (e) {
      if (e.status == 401) onSessionLost?.call();
      return _show(_fromError(e, credential));
    } finally {
      processing = false;
      _notify();
    }
  }

  static ScanResult _fromError(ApiException e, Credential c) => switch (e.code) {
        'TICKET_WRONG_TRIP' => ScanResult(ScanStatus.wrongTrip, credential: c, code: e.code),
        'TICKET_INVALID' || 'INVALID_INPUT' => ScanResult(ScanStatus.invalid, credential: c, ticket: c.ticketNumber, code: e.code),
        'BOARDING_CLOSED' => ScanResult(ScanStatus.boardingClosed, credential: c, code: e.code),
        _ => ScanResult(ScanStatus.failed, credential: c, code: e.code),
      };

  /// Marks the ticket boarded in the local list (once), then reloads the server's list.
  void _applyBoarding(ScanResult r) {
    final m = manifest;
    if (r.status != ScanStatus.boarded && r.status != ScanStatus.alreadyBoarded) return;
    if (m == null || r.ticket == null) {
      unawaited(load());
      return;
    }
    final at = r.boardedAt ?? _clock();
    var found = false;
    final list = <ManifestPassenger>[];
    for (final p in m.passengers) {
      if (p.ticket == r.ticket) {
        found = true;
        list.add(p.withBoarded(at));
      } else {
        list.add(p);
      }
    }
    manifest = m.withPassengers(list);
    if (!found || r.status == ScanStatus.boarded) unawaited(load());
  }

  /// Sends waiting scans again. Stops at the first network failure.
  Future<int> syncPending() async {
    if (_syncing) return 0;
    _syncing = true;
    var done = 0;
    try {
      for (final p in waiting) {
        try {
          var r = await repository.board(trip, p.credential);
          // A lost reply may have boarded it already: a boarding at or after this scan is ours.
          if (r.status == ScanStatus.alreadyBoarded && r.boardedAt != null && !r.boardedAt!.isBefore(p.scannedAt.subtract(const Duration(minutes: 1)))) {
            r = ScanResult(ScanStatus.boarded, ticket: r.ticket, seat: r.seat, name: r.name, boardedAt: r.boardedAt, credential: r.credential);
          }
          await pending.remove(p);
          _applyBoarding(r);
          settled.insert(0, r);
          done++;
        } on NetworkException {
          break;
        } on ApiException catch (e) {
          if (e.status == 401 || e.status == 403 || e.status == 429 || e.status >= 500) {
            if (e.status == 401) onSessionLost?.call();
            break;
          }
          await pending.remove(p);
          settled.insert(0, _fromError(e, p.credential));
          done++;
        }
      }
    } finally {
      _syncing = false;
      _notify();
    }
    if (done > 0) unawaited(load());
    return done;
  }
}
