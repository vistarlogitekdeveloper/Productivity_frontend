import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dpl_api_response.dart';
import '../../core/dpl_api_service.dart';
import '../../models/dpl_downtime_event_detail.dart';
import '../../models/dpl_reports.dart';
import 'dpl_period.dart';

class DplReportRange {
  final DateTime? from;
  final DateTime? to;
  final int? machineId;

  /// "This month so far", as opposed to dates somebody picked. Such a range
  /// moves on with the day; see [DplReportRangeController.moveToToday].
  final bool isMonthToDate;

  const DplReportRange({this.from, this.to, this.machineId}) : isMonthToDate = false;

  DplReportRange.monthToDate(DateTime today, {this.machineId})
      : from = dplMonthStart(today),
        to = today,
        isMonthToDate = true;

  const DplReportRange._({
    required this.from,
    required this.to,
    required this.machineId,
    required this.isMonthToDate,
  });

  static const Object _sentinel = Object();

  DplReportRange copyWith({
    Object? from = _sentinel,
    Object? to = _sentinel,
    Object? machineId = _sentinel,
  }) {
    return DplReportRange._(
      from: identical(from, _sentinel) ? this.from : from as DateTime?,
      to: identical(to, _sentinel) ? this.to : to as DateTime?,
      machineId: identical(machineId, _sentinel)
          ? this.machineId
          : machineId as int?,
      // Choosing a date makes it somebody's own range.
      isMonthToDate: isMonthToDate &&
          identical(from, _sentinel) &&
          identical(to, _sentinel),
    );
  }
}

final dplReportRangeProvider =
    NotifierProvider<DplReportRangeController, DplReportRange>(
  DplReportRangeController.new,
);

class DplReportRangeController extends Notifier<DplReportRange> {
  @override
  DplReportRange build() {
    // This month so far, like the Monthly Chart tab and the MTD chip. It
    // used to be "all time", which made every opening add up every plan
    // ever made. All time is still one tap away: "Clear range" at the top.
    return DplReportRange.monthToDate(ref.read(dplTodayProvider)());
  }

  void set(DplReportRange range) => state = range;

  /// Brings "this month so far" up to today. An app that stays open past
  /// midnight would otherwise leave the new day out of every total. Dates
  /// that somebody picked stay as they are.
  void moveToToday() {
    if (!state.isMonthToDate) return;
    final today = ref.read(dplTodayProvider)();
    if (state.to == today) return;
    state = DplReportRange.monthToDate(today, machineId: state.machineId);
  }
}

final dplPlanVsActualReportProvider = FutureProvider.autoDispose<
    DplApiResponse<DplPlanVsActualReport>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  // One row per machine, added up by the database. Without `group_by` the
  // server sends a row for every plan, and these screens only ever show the
  // sum per machine.
  return ref.watch(dplApiServiceProvider).reportPlanVsActual(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
        groupBy: const ['machine'],
      );
});

final dplDowntimeReportProvider = FutureProvider.autoDispose<
    DplApiResponse<DplDowntimeReport>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  return ref.watch(dplApiServiceProvider).reportDowntime(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
      );
});

/// Same downtime report, aggregated per (day × reason). Drives the
/// combined date-wise view on the Downtime tab — each date card lists
/// its individual reasons with minutes and event counts.
final dplDowntimeByDateReportProvider = FutureProvider.autoDispose<
    DplApiResponse<DplDowntimeReport>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  return ref.watch(dplApiServiceProvider).reportDowntime(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
        groupBy: const ['day', 'reason'],
      );
});

/// Flat per-event downtime list with reason + remarks. Powers the
/// "Reason Matrix" segment on the Downtime tab.
final dplDowntimeEventsProvider = FutureProvider.autoDispose<
    DplApiResponse<List<DplDowntimeEventDetail>>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  return ref.watch(dplApiServiceProvider).listDowntimeEvents(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
      );
});

/// Which sub-view of the Downtime tab is currently active. Lifted to
/// the provider layer so the parent screen's AppBar download button
/// can route to the correct exporter without prop-drilling through
/// the segmented control.
enum DplDowntimeSubView { summary, reasonMatrix }

class DplDowntimeSubViewController extends Notifier<DplDowntimeSubView> {
  @override
  DplDowntimeSubView build() => DplDowntimeSubView.summary;

  void set(DplDowntimeSubView v) => state = v;
}

final dplDowntimeSubViewProvider =
    NotifierProvider<DplDowntimeSubViewController, DplDowntimeSubView>(
  DplDowntimeSubViewController.new,
);


final dplSupervisorPerformanceReportProvider = FutureProvider.autoDispose<
    DplApiResponse<DplSupervisorPerformanceReport>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  return ref.watch(dplApiServiceProvider).reportSupervisorPerformance(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
      );
});

final dplPartWiseReportProvider = FutureProvider.autoDispose<
    DplApiResponse<DplPartWiseReport>>((ref) async {
  final r = ref.watch(dplReportRangeProvider);
  return ref.watch(dplApiServiceProvider).reportPartWise(
        from: r.from,
        to: r.to,
        machineId: r.machineId,
      );
});
