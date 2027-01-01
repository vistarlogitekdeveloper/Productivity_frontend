import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/summary/providers/dispatch_slips_provider.dart';
import 'package:productivity_tracker/features/dpl/summary/screens/production_summary_screen.dart';

/// The counts on the Production Summary cards. The app used to count the
/// newest 200 slips; on 1 January 2027 that was 200 of 4,536 open ones.
void main() {
  Future<(Map<String, DplBucketSlipCounts>, RequestOptions)> ask(Object data) async {
    late RequestOptions asked;
    final dio = Dio(BaseOptions(baseUrl: 'http://test.invalid'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        asked = o;
        h.resolve(Response(
          requestOptions: o,
          statusCode: 200,
          data: {'success': true, 'data': data},
        ));
      }));
    final container = ProviderContainer(
      overrides: [dplApiServiceProvider.overrideWithValue(DplApiService(dio))],
    );
    addTearDown(container.dispose);
    container.listen(dplBucketSlipCountsProvider, (_, _) {});
    final counts = await container.read(dplBucketSlipCountsProvider.future);
    return (counts, asked);
  }

  Map<String, Object> row(int part, String status, int count, int qty) =>
      {'machine_id': 4, 'part_id': part, 'status': status, 'count': count, 'qty': qty};

  test('the server counts every slip, and the app shows its numbers', () async {
    final (counts, asked) = await ask({
      'items': <Object>[],
      'pagination': {'page': 1, 'limit': 200, 'total': 0, 'totalPages': 0},
      'bucket_counts': [
        row(7, 'pending_pdi', 1506, 90360),
        row(7, 'approved', 12, 300),
        row(8, 'rejected', 1, 5),
      ],
    });
    expect(asked.path, '/dispatch/slips');
    expect(asked.queryParameters['bucket_counts'], 'only');
    final first = counts[dplBucketKey(4, 7)]!;
    expect((first.pendingPdi.count, first.pendingPdi.qty), (1506, 90360));
    expect((first.approved.count, first.approved.qty), (12, 300));
    expect(first.totalCount, 1518);
    expect(counts[dplBucketKey(4, 8)]!.rejected.count, 1);
    expect(counts, hasLength(2));
  });

  test('a server that does not count yet sends its newest slips, counted as before', () async {
    Map<String, Object> slip(int id, String status, int qty) =>
        {'id': id, 'machine_id': 4, 'part_id': 7, 'status': status, 'qty': qty};
    final (counts, asked) = await ask({
      'items': [slip(1, 'approved', 10), slip(2, 'approved', 5), slip(3, 'pending_qa', 1)],
      'pagination': {'page': 1, 'limit': 200, 'total': 3, 'totalPages': 1},
    });
    expect(asked.queryParameters['limit'], 200);
    final c = counts[dplBucketKey(4, 7)]!;
    expect((c.approved.count, c.approved.qty, c.pendingQa.count), (2, 15, 1));
  });

  testWidgets('a large count is shown whole, a small one stays a circle', (tester) async {
    Widget chip(int count) => DplPipelineChip(
          label: 'Pending PDI',
          entry: DplStatusSlipQty(count: count, qty: 90360),
          fg: Colors.brown,
          bg: Colors.amber,
          onTap: () {},
        );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SizedBox(height: 30, child: Row(children: [chip(3), chip(1506)]))),
    ));
    Size badge(String text) => tester.getSize(
        find.ancestor(of: find.text(text), matching: find.byType(Container)).first);
    Size number(String text) => tester.getSize(find.text(text));
    expect(badge('3'), const Size(18, 18));
    expect(badge('1,506').height, 18);
    expect(badge('1,506').width, greaterThanOrEqualTo(number('1,506').width + 7));
    expect(number('1,506').height, lessThan(14), reason: 'on one line');
  });
}
