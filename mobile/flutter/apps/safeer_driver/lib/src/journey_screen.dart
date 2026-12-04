import 'package:flutter/material.dart';
import 'package:safeer_core/safeer_core.dart';

import 'app.dart';
import 'boarding_controller.dart';

/// D122: the journey step by step. The driver starts the trip (passengers may still be
/// missing), marks each stop reached, marks the destination, then closes the trip.
/// The server checks the order; this screen only offers the next sensible steps.
class JourneyScreen extends StatelessWidget {
  const JourneyScreen({super.key, required this.trip, required this.controller});
  final DriverTrip trip;
  final BoardingController controller;

  Future<void> _step(BuildContext context, String question, Future<bool> Function() action) async {
    final s = SafeerStrings.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(question),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(s.confirm)),
        ],
      ),
    );
    if (ok == true) await action();
  }

  Future<void> _shareLocation(BuildContext context) async {
    final s = SafeerStrings.of(context);
    final location = DriverScope.of(context).session.location;
    if (location == null) return;
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(s.isArabic ? 'مشاركة موقع الحافلة' : 'Share bus location'),
      content: Text(s.isArabic
        ? 'يرى مالك الشركة المحدد موقع الحافلة أثناء الرحلة، حتى في الخلفية. يظهر إشعار ويمكنك إيقاف المشاركة.'
        : 'The designated company owner can see the bus during this trip, including in the background. Android shows a notification and you can stop sharing.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.confirm)),
      ],
    ));
    if (!context.mounted || ok != true) return;
    if (!await location.start(trip, arabic: s.isArabic) && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.isArabic
        ? 'تحقق من أذونات الموقع والإشعارات.'
        : 'Could not share location. Check location and notification permissions.')));
    }
  }

  Future<void> _report(BuildContext context, String kind, String label) async {
    final s = SafeerStrings.of(context);
    final note = await showDialog<String>(
      context: context,
      builder: (context) {
        var text = '';
        return AlertDialog(
          title: Text(label),
          content: TextField(
            maxLength: 450,
            maxLines: 3,
            onChanged: (value) => text = value.trim(),
            decoration: InputDecoration(labelText: s.isArabic ? 'ماذا حدث؟' : 'What happened?'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
            FilledButton(onPressed: () {
              if (text.isNotEmpty) Navigator.pop(context, text);
            }, child: Text(s.confirm)),
          ],
        );
      },
    );
    if (note != null) await controller.reportIncident(kind, '$label: $note');
  }

  @override
  Widget build(BuildContext context) {
    final s = SafeerStrings.of(context);
    final c = controller;
    final location = DriverScope.of(context).session.location;
    return Scaffold(
      appBar: AppBar(title: Text(s.journeyTitle)),
      body: ListenableBuilder(
        listenable: Listenable.merge([c, location]),
        builder: (context, _) {
          final m = c.manifest;
          final p = c.progress;
          final next = p?.stops.where((stop) => !stop.reached).firstOrNull;
          final f = SafeerFormat.of(context);
          final t = Theme.of(context).textTheme;
          String at(DateTime? v) => v == null ? '' : f.time(SafeerFormat.inZone(v, trip.timezone));
          final busy = c.journeyBusy || c.journeyBlocked;
          final live = trip.status == 'published';
          return RefreshIndicator(
            onRefresh: c.load,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (DriverScope.of(context).session.repository.isDemo) const Padding(padding: EdgeInsets.only(bottom: 12), child: DemoBanner()),
              Text(trip.route.pick(s.isArabic), style: t.titleMedium),
              const SizedBox(height: 8),
              if (p != null)
                StatusBadge(
                  icon: p.closed ? Icons.task_alt : p.arrived ? Icons.flag_outlined : p.started ? Icons.directions_bus : Icons.schedule,
                  label: p.closed ? s.tripClosed : p.arrived ? s.journeyAtDestination : p.started ? s.journeyOnTheWay : s.journeyNotStarted,
                  tone: p.closed ? StatusTone.success : p.started ? StatusTone.info : StatusTone.neutral,
                ),
              if (location != null && live && p?.started == true && p?.arrived == false)
                OutlinedButton.icon(
                  icon: Icon(location.sharing(trip.id) ? Icons.location_on : Icons.location_off_outlined),
                  onPressed: location.sharing(trip.id) ? location.stop : () => _shareLocation(context),
                  label: Text(location.sharing(trip.id)
                    ? (s.isArabic ? 'الموقع قيد المشاركة، إيقاف' : 'Location sharing is on · Stop')
                    : (s.isArabic ? 'مشاركة موقع الحافلة' : 'Share bus location')),
                ),
              if (c.waitingJourneyCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: StatusBadge(
                    icon: Icons.cloud_upload_outlined,
                    label: s.isArabic ? 'تحديثات محفوظة بانتظار المزامنة' : 'Updates saved on this device, awaiting sync',
                    tone: StatusTone.warning,
                  ),
                ),
              if (c.journeyBlocked)
                OutlinedButton.icon(
                  onPressed: () => c.syncJourney(retry: true),
                  icon: const Icon(Icons.sync),
                  label: Text(s.isArabic ? 'إعادة المزامنة' : 'Retry sync'),
                ),
              if (c.journeyError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: StatusBadge(icon: Icons.error_outline, label: driverError(s, c.journeyError!), tone: StatusTone.error),
                ),
              const SizedBox(height: 16),
              if (m == null && c.loadError != null)
                MessageState(icon: Icons.cloud_off_outlined, title: driverError(s, c.loadError!), onAction: c.load)
              else if (p == null)
                LoadingCards(label: s.loadingTrip, count: 3, height: 72)
              else ...[
                for (final stop in p.stops)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SolidCard(
                      glass: true,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Icon(stop.reached ? Icons.check_circle : Icons.radio_button_unchecked, color: stop.reached ? Colors.green.shade700 : null),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(stop.place.pick(s.isArabic), style: t.titleSmall),
                              Text(
                                [
                                  if (stop.plannedAt != null) s.plannedAt(at(stop.plannedAt)),
                                  if (stop.reached) stop.index == 0 ? s.startedAt(at(stop.reachedAt)) : s.reachedAt(at(stop.reachedAt)),
                                ].join(' · '),
                                style: t.bodySmall,
                              ),
                            ]),
                          ),
                        ]),
                        if (live && !stop.reached && stop.index == 0) ...[
                          const SizedBox(height: 10),
                          PrimaryButton(
                            label: s.startTrip,
                            icon: Icons.play_arrow,
                            busy: busy,
                            onPressed: busy ? null : () => _step(context, s.startTripConfirm(c.expectedCount - c.boardedCount), () async {
                              final started = await c.recordEvent('departed');
                              if (started && c.manifest?.progress?.started == true && location != null && context.mounted) {
                                await _shareLocation(context);
                              }
                              return started;
                            }),
                          ),
                        ] else if (live && stop == next && p.canReach(stop)) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _step(context, s.stopConfirm, () => c.reachStop(stop.index)),
                            icon: const Icon(Icons.place_outlined),
                            label: Text(s.arrivedAtStop),
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                          ),
                        ] else if (live && p.started && !p.arrived && stop == next && stop.index == p.lastIndex) ...[
                          const SizedBox(height: 10),
                          PrimaryButton(
                            label: s.destinationReached,
                            icon: Icons.flag_outlined,
                            busy: busy,
                            onPressed: busy ? null : () => _step(context, s.destinationConfirm, () async {
                              final arrived = await c.recordEvent('arrived');
                              if (arrived && location?.sharing(trip.id) == true) await location?.stop();
                              return arrived;
                            }),
                          ),
                        ],
                      ]),
                    ),
                  ),
                if (live && p.arrived && !p.closed) ...[
                  const SizedBox(height: 8),
                  PrimaryButton(
                    label: s.closeTrip,
                    icon: Icons.lock_outline,
                    busy: busy,
                    onPressed: busy ? null : () => _step(context, s.closeConfirm, () => c.recordEvent('closed')),
                  ),
                ],
                if (live && p.started && !p.arrived)
                  SolidCard(
                    glass: true,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(s.isArabic ? 'توقف أثناء الرحلة' : 'Unplanned stop', style: t.titleSmall),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => _report(context, 'breakdown', s.isArabic ? 'عطل ميكانيكي' : 'Mechanical stop'),
                        icon: const Icon(Icons.build_outlined),
                        label: Text(s.isArabic ? 'عطل ميكانيكي' : 'Mechanical stop'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => _report(context, 'safety', s.isArabic ? 'حادث' : 'Accident'),
                        icon: const Icon(Icons.warning_amber_outlined),
                        label: Text(s.isArabic ? 'حادث' : 'Accident'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => _report(context, 'other', s.isArabic ? 'توقف آخر' : 'Custom stop'),
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: Text(s.isArabic ? 'توقف آخر' : 'Custom stop'),
                      ),
                    ]),
                  ),
                if (p.closed) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${s.tripClosed} · ${at(p.closedAt)}', style: t.titleSmall)),
              ],
            ]),
          );
        },
      ),
    );
  }
}
