import 'package:flutter/material.dart';

import '../analytics/analytics_page.dart';
import 'body_page.dart';

/// 「體態」 tab: the measurements and the trends, as two sub-tabs (keeps the
/// bottom navigation short on phones).
class BodyTabs extends StatelessWidget {
  const BodyTabs({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(tabs: [Tab(text: '紀錄'), Tab(text: '趨勢')]),
        Expanded(
          // No swiping between the two: the charts use horizontal drags.
          child: TabBarView(
            physics: NeverScrollableScrollPhysics(),
            children: [BodyPage(), AnalyticsPage()],
          ),
        ),
      ],
    ),
  );
}
