import 'package:flutter/material.dart';

import '../design/dpl_format.dart';
import '../design/dpl_theme.dart';

/// One small line above data that is still shown although the last refresh
/// failed: since when it is not refreshed, and what happens next.
class DplStaleNote extends StatelessWidget {
  /// When the data on the screen came from the server.
  final DateTime since;

  /// "Trying again…" on a screen that refreshes itself, otherwise what the
  /// person can do.
  final String next;

  const DplStaleNote({
    super.key,
    required this.since,
    this.next = 'Pull down to try again.',
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: DplColors.warning),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Not refreshed since ${DplFormat.time(since)}. $next',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: DplColors.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
