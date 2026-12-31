import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/dpl_format.dart';

/// Today at the plant (the Indian calendar day). A provider so that a test
/// can choose the day.
final dplTodayProvider = Provider<DateTime Function()>((_) => DplFormat.calendarDay);

/// The first day of [day]'s month.
DateTime dplMonthStart(DateTime day) => DateTime(day.year, day.month, 1);
