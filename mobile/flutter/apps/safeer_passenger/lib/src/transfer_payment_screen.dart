import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:safeer_core/safeer_core.dart';

import 'app.dart';

class TransferPaymentScreen extends StatefulWidget {
  const TransferPaymentScreen({
    super.key,
    required this.booking,
    required this.bookingKey,
  });
  final Booking booking;
  final String bookingKey;

  @override
  State<TransferPaymentScreen> createState() => _TransferPaymentScreenState();
}

class _TransferPaymentScreenState extends State<TransferPaymentScreen> {
  static const _picker = MethodChannel('safeer/payment-proof');
  final _reference = TextEditingController();
  late Booking _booking = widget.booking;
  Uint8List? _proof;
  String? _type;
  String? _error;
  bool _busy = false;
  bool _bank = false;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  String _text(String en, String ar) =>
      SafeerStrings.of(context).isArabic ? ar : en;

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final picked = await _picker.invokeMapMethod<String, Object?>('pick');
      if (!mounted || picked == null) return;
      setState(() {
        _proof = picked['data'] as Uint8List;
        _type = picked['type'] as String;
        _error = null;
      });
    } on PlatformException {
      if (mounted) {
        setState(
          () => _error = _text(
            'Choose a supported file up to 8 MB.',
            'اختر ملفاً مدعوماً بحجم لا يتجاوز ٨ ميغابايت.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(bool bank, int? revision) async {
    final scope = PassengerScope.of(context);
    final repository = scope.repository;
    if (repository is! LivePassengerRepository) return;
    if (bank &&
        (_proof == null ||
            _reference.text.trim().isEmpty ||
            revision == null)) {
      setState(
        () => _error = _text(
          'Enter the transfer reference and attach proof.',
          'أدخل مرجع التحويل وأرفق الإثبات.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fresh = await repository.choosePayment(
        _booking.reference,
        widget.bookingKey,
        transferReference: bank ? _reference.text.trim() : null,
        proof: bank ? 'data:$_type;base64,${base64Encode(_proof!)}' : null,
        destinationRevision: bank ? revision : null,
      );
      await scope.myTrips.add(widget.bookingKey, fresh);
      if (mounted) {
        setState(() {
          _booking = fresh;
          _proof = null;
          _type = null;
        });
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'STALE_VERSION' || error.code == 'METHOD_DISABLED') {
        await _refresh();
        if (mounted) {
          setState(
            () => _error = _text(
              'Review the updated receiving instructions before sending money.',
              'راجع تعليمات التحويل المحدثة قبل إرسال المبلغ.',
            ),
          );
        }
      } else {
        setState(
          () => _error = _text(
            'Could not submit this payment choice. Check your booking and try again.',
            'تعذر حفظ طريقة الدفع. تحقق من حجزك وحاول مرة أخرى.',
          ),
        );
      }
    } on NetworkException {
      if (mounted) {
        setState(
          () => _error = _text(
            'Could not reach Safeer. Try again.',
            'تعذر الاتصال بسفير. حاول مرة أخرى.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    final scope = PassengerScope.of(context);
    try {
      final fresh = await scope.repository.booking(
        _booking.reference,
        widget.bookingKey,
      );
      await scope.myTrips.add(widget.bookingKey, fresh);
      if (mounted) setState(() => _booking = fresh);
    } on ApiException {
      if (mounted) {
        setState(
          () => _error = _text(
            'Could not refresh this booking.',
            'تعذر تحديث الحجز.',
          ),
        );
      }
    } on NetworkException {
      if (mounted) {
        setState(
          () => _error = _text(
            'Could not refresh this booking.',
            'تعذر تحديث الحجز.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final payment = _booking.json['paymentChoice'] as Map?;
    final destination = payment?['destination'] as Map?;
    final cash = payment?['cash'] != false;
    final bank = payment?['bankak'] == true && destination != null;
    final showBank = bank && (_bank || !cash);
    final status = payment?['status'];
    final pending = status == 'submitted' || status == 'approved';
    final held = _booking.statusAt(DateTime.now()) == BookingStatus.held;
    final image = destination?['qr'];
    return Scaffold(
      appBar: AppBar(title: Text(_text('Payment methods', 'طرق الدفع'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(_booking.reference, textDirection: TextDirection.ltr),
            Text(
              SafeerFormat.of(context)
                  .money(_booking.amountMinor, _booking.currency),
            ),
            if (status == 'submitted')
              Text(
                _text(
                  'Your proof is awaiting review.',
                  'إثبات الدفع بانتظار المراجعة.',
                ),
              ),
            if (status == 'rejected')
              Text(
                _text(
                  'Proof rejected: ${payment?['rejectionReason'] ?? ''}',
                  'رُفض الإثبات: ${payment?['rejectionReason'] ?? ''}',
                ),
              ),
            if (_booking.status == BookingStatus.confirmed) ...[
              Text(
                _text(
                  'Payment confirmed. Open My Trips for your ticket.',
                  'تأكد الدفع. افتح رحلاتي لعرض تذكرتك.',
                ),
              ),
              if (payment?['receipt'] case final String receipt)
                InfoPair(
                  label: _text('Receipt number', 'رقم الإيصال'),
                  value: receipt,
                  ltrValue: true,
                ),
            ],
            if (held && !pending) ...[
              if (cash && bank)
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(
                        _text('Cash at the station', 'الدفع نقداً في المحطة'),
                      ),
                      selected: !showBank,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _bank = false),
                    ),
                    ChoiceChip(
                      label: Text(_text('Bank transfer', 'تحويل بنكي')),
                      selected: showBank,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _bank = true),
                    ),
                  ],
                ),
              if (!showBank && cash) ...[
                Text(
                  _text(
                    'Give your booking reference at the station before the hold ends.',
                    'قدّم مرجع حجزك في المحطة قبل انتهاء المهلة.',
                  ),
                ),
                if (status != 'cash')
                  PrimaryButton(
                    label: _text('Choose cash', 'اختر الدفع نقداً'),
                    onPressed: _busy ? null : () => _send(false, null),
                  ),
              ],
              if (showBank) ...[
                InfoPair(
                  label: _text('Bank or service', 'البنك أو الخدمة'),
                  value: destination['bank'] as String,
                ),
                InfoPair(
                  label: _text('Account holder', 'اسم صاحب الحساب'),
                  value: destination['holder'] as String,
                ),
                InfoPair(
                  label: _text('Account number', 'رقم الحساب'),
                  value: destination['account'] as String,
                  ltrValue: true,
                ),
                if (image is String)
                  Image.memory(
                    UriData.parse(image).contentAsBytes(),
                    width: 150,
                    height: 150,
                    semanticLabel: _text('Payment QR code', 'رمز الدفع'),
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                TextField(
                  controller: _reference,
                  enabled: !_busy,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: _text('Transfer reference', 'مرجع التحويل'),
                  ),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _pick,
                  child: Text(
                    _text(
                      _proof == null
                          ? 'Choose proof file'
                          : 'Replace proof file',
                      _proof == null
                          ? 'اختر ملف الإثبات'
                          : 'استبدل ملف الإثبات',
                    ),
                  ),
                ),
                PrimaryButton(
                  label: _text('Upload proof', 'رفع الإثبات'),
                  onPressed: _busy
                      ? null
                      : () => _send(true, destination['revision'] as int),
                ),
              ],
              if (!cash && !bank)
                Text(
                  _text(
                    'Payment options are unavailable. Contact the company.',
                    'خيارات الدفع غير متاحة. تواصل مع الشركة.',
                  ),
                ),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Semantics(liveRegion: true, child: Text(_error!)),
            TextButton(
              onPressed: _busy ? null : _refresh,
              child: Text(_text('Refresh payment status', 'حدّث حالة الدفع')),
            ),
          ],
        ),
      ),
    );
  }
}
