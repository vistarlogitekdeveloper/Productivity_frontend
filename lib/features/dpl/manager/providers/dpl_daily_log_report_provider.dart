import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/dpl_api_response.dart';
import '../../core/dpl_api_service.dart';
import '../../models/dpl_production_plan.dart';
import '../../models/dpl_production_plan_item.dart';
import 'dpl_reports_provider.dart';

/// One row in the Daily Log report — a flattened combination of one
/// production-plan + one of its items. Computed fields (durations,
/// completion %) are derived from raw startTime/endTime/qty values.
class DplDailyLogRow {
  final DateTime planDate;
  final int planId;
  final int machineId;
  final String machineName;
  final String supervisorName;
  final int? itemId;
  final int? planNo;
  final String partLabel;
  final String shiftLabel;
  final String status;
  final int planQty;
  final int actualQty;
  final DateTime? startTime;
  final DateTime? endTime;
  /// Total downtime against this item in minutes (sum of paused durations).
  final int downtimeMinutes;
  final String reasonOrRemarks;

  const DplDailyLogRow({
    required this.planDate,
    required this.planId,
    required this.machineId,
    required this.machineName,
    required this.supervisorName,
    required this.partLabel,
    required this.shiftLabel,
    required this.status,
    required this.planQty,
    required this.actualQty,
    required this.startTime,
    required this.endTime,
    required this.downtimeMinutes,
    required this.reasonOrRemarks,
    this.itemId,
    this.planNo,
  });

  /// End − Start, in minutes. Null when the item never ran.
  int? get runMinutes {
    final s = startTime;
    final e = endTime;
    if (s == null || e == null) return null;
    final diff = e.difference(s).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  /// Run minutes minus downtime, clamped to ≥ 0.
  int? get effectiveRunMinutes {
    final r = runMinutes;
    if (r == null) return null;
    final effective = r - downtimeMinutes;
    return effective < 0 ? 0 : effective;
  }

  double get completionPct => planQty <= 0 ? 0 : actualQty / planQty;

  static DplDailyLogRow fromPlanItem({
    required DplProductionPlan plan,
    required DplProductionPlanItem item,
  }) {
    final part = [
      if (item.partNumber.trim().isNotEmpty) item.partNumber.trim(),
      if (item.partDescription.trim().isNotEmpty)
        item.partDescription.trim()
      else if (item.partName.trim().isNotEmpty)
        item.partName.trim(),
    ].join(' • ');

    String shiftLabel = (item.shiftCode ?? '').trim();
    if (shiftLabel.isEmpty && item.shiftId != null) {
      shiftLabel = '#${item.shiftId}';
    }
    if (shiftLabel.isEmpty) shiftLabel = '-';

    String reason = (item.remarks ?? '').trim();
    if (reason.isEmpty) reason = (plan.remarks ?? '').trim();

    return DplDailyLogRow(
      planDate: plan.planDate,
      planId: plan.id,
      machineId: plan.machineId,
      machineName: plan.machineName.isEmpty
          ? 'Machine #${plan.machineId}'
          : plan.machineName,
      supervisorName: plan.supervisorName,
      itemId: item.id,
      planNo: item.planNo,
      partLabel: part.isEmpty ? '-' : part,
      shiftLabel: shiftLabel,
      status: item.status,
      planQty: item.planQty,
      actualQty: item.actualQty,
      startTime: item.startTime,
      endTime: item.endTime,
      // Use the split `downtime_minutes` field when the backend
      // provided it. Fall back to `totalPausedMinutes` for older
      // responses where the split wasn't available — that legacy
      // accumulator includes manual pauses too, so it's a best-effort
      // approximation, not a perfect match.
      downtimeMinutes: item.downtimeMinutes > 0
          ? item.downtimeMinutes
          : item.totalPausedMinutes,
      reasonOrRemarks: reason.isEmpty ? '-' : reason,
    );
  }

  /// Synthetic row used when a plan has no items at all (e.g. header
  /// freshly created with no item rows yet). Lets the date appear in
  /// the report instead of being silently dropped. With [partsLoaded] false
  /// the plan may well have parts, and the row says that they are not here.
  static DplDailyLogRow fromPlanWithoutItems(
    DplProductionPlan plan, {
    bool partsLoaded = true,
  }) {
    return DplDailyLogRow(
      planDate: plan.planDate,
      planId: plan.id,
      machineId: plan.machineId,
      machineName: plan.machineName.isEmpty
          ? 'Machine #${plan.machineId}'
          : plan.machineName,
      supervisorName: plan.supervisorName,
      partLabel: partsLoaded ? '-' : 'Parts not loaded',
      shiftLabel: plan.shiftLabel.isEmpty ? '-' : plan.shiftLabel,
      status: plan.status,
      planQty: plan.totalPlanQty,
      actualQty: plan.totalActualQty,
      startTime: null,
      endTime: null,
      downtimeMinutes: 0,
      reasonOrRemarks: (plan.remarks ?? '').trim().isEmpty
          ? '-'
          : plan.remarks!.trim(),
    );
  }
}

class DplDailyLogReport {
  final List<DplDailyLogRow> rows;

  /// The plans that are here without their parts; null when all is there.
  final DplDailyLogMissing? missing;

  const DplDailyLogReport({required this.rows, this.missing});
  factory DplDailyLogReport.empty() => const DplDailyLogReport(rows: []);

  bool get isEmpty => rows.isEmpty;
}

/// Plans whose parts could not be loaded. The screen, the Excel and the PDF
/// all say so with the same words, so that none of them looks complete.
class DplDailyLogMissing {
  /// So many plans have no parts here, of [ofPlans] in the range.
  final int plans;
  final int ofPlans;

  /// The first and the last day such a plan is on.
  final DateTime from;
  final DateTime to;

  /// The server gives parts for only so many plans at a time, so a shorter
  /// period helps. Otherwise something failed on the way.
  final bool tooMany;

  const DplDailyLogMissing({
    required this.plans,
    required this.ofPlans,
    required this.from,
    required this.to,
    required this.tooMany,
  });

  String get note {
    final day = DateFormat('d MMM yyyy');
    final days = from == to ? day.format(from) : '${day.format(from)} to ${day.format(to)}';
    return 'Not complete: the parts of $plans of $ofPlans plans are missing ($days). '
        'Their quantities are in the totals, their run time and downtime are not.';
  }

  String get advice => tooMany
      ? 'Choose a shorter period to see them.'
      : 'Pull down to try again.';
}

/// Daily Log report — the plans of the active report range, flattened
/// (plan × item) into one row per item.
///
/// The plan list says which plans there are, with their quantities; it has no
/// parts. Those come from [_loadParts]. A plan whose parts did not come keeps
/// its row, and [DplDailyLogReport.missing] says so.
final dplDailyLogReportProvider =
    FutureProvider.autoDispose<DplApiResponse<DplDailyLogReport>>((ref) async {
  final range = ref.watch(dplReportRangeProvider);
  final api = ref.watch(dplApiServiceProvider);

  final listRes = await api.listPlans(
    from: range.from,
    to: range.to,
    machineId: range.machineId,
  );
  if (listRes.isError) {
    return DplApiResponse<DplDailyLogReport>.error(
      listRes.error ?? 'Failed to load plans.',
      code: listRes.code,
      statusCode: listRes.statusCode,
    );
  }

  final plans = listRes.data ?? const <DplProductionPlan>[];
  final (:withParts, :tooMany) = plans.isEmpty
      ? (withParts: const <int, DplProductionPlan>{}, tooMany: false)
      : await _loadParts(api, range, plans);

  final rows = <DplDailyLogRow>[];
  void add(DplProductionPlan plan, {required bool partsLoaded}) {
    if (plan.items.isEmpty) {
      rows.add(DplDailyLogRow.fromPlanWithoutItems(plan, partsLoaded: partsLoaded));
      return;
    }
    for (final item in plan.items) {
      rows.add(DplDailyLogRow.fromPlanItem(plan: plan, item: item));
    }
  }

  final listed = <int>{};
  final without = <DplProductionPlan>[];
  for (final plan in plans) {
    listed.add(plan.id);
    final full = withParts[plan.id];
    if (full == null) without.add(plan);
    add(full ?? plan, partsLoaded: full != null);
  }
  // Entered between the list and its parts.
  for (final plan in withParts.values) {
    if (!listed.contains(plan.id)) add(plan, partsLoaded: true);
  }

  rows.sort((a, b) {
    final byDate = a.planDate.compareTo(b.planDate);
    if (byDate != 0) return byDate;
    final byMachine = a.machineName.compareTo(b.machineName);
    if (byMachine != 0) return byMachine;
    final byPlanNo = (a.planNo ?? 0).compareTo(b.planNo ?? 0);
    if (byPlanNo != 0) return byPlanNo;
    // Two shifts of one machine on one day: always in the same order.
    final byPlan = a.planId.compareTo(b.planId);
    if (byPlan != 0) return byPlan;
    return (a.itemId ?? 0).compareTo(b.itemId ?? 0);
  });

  without.sort((a, b) => a.planDate.compareTo(b.planDate));
  return DplApiResponse<DplDailyLogReport>.ok(
    DplDailyLogReport(
      rows: rows,
      missing: without.isEmpty
          ? null
          : DplDailyLogMissing(
              plans: without.length,
              ofPlans: plans.length,
              from: without.first.planDate,
              to: without.last.planDate,
              tooMany: tooMany,
            ),
    ),
  );
});

typedef _Parts = ({Map<int, DplProductionPlan> withParts, bool tooMany});

/// The plans of the range with their parts, by plan id. Stops at the first
/// portion that fails; what is not in the answer is missing.
Future<_Parts> _loadParts(
  DplApiService api,
  DplReportRange range,
  List<DplProductionPlan> plans,
) async {
  final withParts = <int, DplProductionPlan>{};
  int? after = 0;
  while (after != null) {
    final res = await api.listPlansWithItems(
      from: range.from,
      to: range.to,
      machineId: range.machineId,
      afterId: after,
    );
    if (res.isError && res.statusCode == 404 && after == 0) {
      return _loadPartsOneByOne(api, plans);
    }
    final portion = res.data;
    if (res.isError || portion == null) break;
    for (final plan in portion.plans) {
      withParts[plan.id] = plan;
    }
    final next = portion.nextAfterId;
    after = next != null && next > after ? next : null;
  }
  return (withParts: withParts, tooMany: false);
}

/// For a server without [DplApiService.listPlansWithItems]: one question per
/// plan, and only so many of them.
Future<_Parts> _loadPartsOneByOne(
  DplApiService api,
  List<DplProductionPlan> plans,
) async {
  const detailFetchCap = 60;
  final withParts = <int, DplProductionPlan>{};
  for (final plan in plans.take(detailFetchCap)) {
    final detail = await api.getPlan(plan.id);
    if (detail.isOk && detail.data != null) withParts[plan.id] = detail.data!;
  }
  return (withParts: withParts, tooMany: plans.length > detailFetchCap);
}
