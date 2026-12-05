import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safeer_core/safeer_core.dart';
import 'package:safeer_passenger/src/app.dart';

class _TransferRepository extends LivePassengerRepository {
  _TransferRepository(this.row)
    : super(SafeerApi(origin: Uri.parse('http://127.0.0.1:4320')));
  final Booking row;
  Map<String, Object?>? submission;

  @override
  Future<List<City>> cities() async => [];

  @override
  Future<Booking> booking(String reference, String key) async => row;

  @override
  Future<Booking> choosePayment(
    String reference,
    String key, {
    String? transferReference,
    String? proof,
    int? destinationRevision,
  }) async {
    submission = {
      'booking': reference,
      'key': key,
      'reference': transferReference,
      'proof': proof,
      'revision': destinationRevision,
    };
    return Booking({
      ...row.json,
      'paymentChoice': {'status': 'submitted'},
    });
  }
}

void main() {
  setUpAll(prepareSafeerFormats);

  testWidgets(
    'bank-only held booking uploads the selected proof and revision',
    (tester) async {
      const channel = MethodChannel('safeer/payment-proof');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4 Fictional proof'));
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {'type': 'application/pdf', 'data': bytes},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final held = Booking({
        'reference': 'SF-FICTBANK',
        'status': 'held',
        'expiresAt': now.add(const Duration(minutes: 30)).toIso8601String(),
        'departureAt': now.add(const Duration(days: 2)).toIso8601String(),
        'date': '2026-12-30',
        'time': '07:00',
        'currency': 'SDG',
        'amountMinor': 7000,
        'seats': ['1'],
        'paymentChoice': {
          'cash': false,
          'bankak': true,
          'destination': {
            'revision': 2,
            'bank': 'Fictional Bank',
            'holder': 'Fictional Company',
            'account': 'FIC-02',
          },
        },
      });
      final repository = _TransferRepository(held);
      final disk = MemoryStore();
      final store = TripStore(disk);
      await store.save('fictional-booking-key', held, at: now);
      await tester.pumpWidget(
        PassengerApp(
          repository: repository,
          trips: store,
          settings: AppSettings(disk)..locale = const Locale('en'),
          config: SafeerConfig(demo: false, origin: repository.api.origin),
          initialTab: 1,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payment methods'));
      await tester.pumpAndSettle();
      expect(find.text('FIC-02'), findsOneWidget);
      expect(find.text('Choose cash'), findsNothing);
      await tester.enterText(find.byType(TextField), 'FICTIONAL-REF');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Choose proof file'));
      await tester.tap(find.text('Choose proof file'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Upload proof'));
      await tester.tap(find.text('Upload proof'));
      await tester.pumpAndSettle();
      expect(repository.submission, {
        'booking': held.reference,
        'key': 'fictional-booking-key',
        'reference': 'FICTIONAL-REF',
        'proof': 'data:application/pdf;base64,${base64Encode(bytes)}',
        'revision': 2,
      });
      expect(find.text('Your proof is awaiting review.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
