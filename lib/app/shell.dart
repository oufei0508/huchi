import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../features/ai/ai_page.dart';
import '../features/analytics/analytics_page.dart';
import '../features/body_metrics/body_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/food_tracking/food_page.dart';
import '../features/settings/settings_page.dart';
import '../features/workout/workout_page.dart';
import '../widgets/common.dart';
import 'app_info.dart';
import 'view_state.dart';
import '../widgets/fox_mascot.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _dests = [
  _Dest('首頁', Icons.home_outlined, Icons.home),
  _Dest('飲食', Icons.restaurant_outlined, Icons.restaurant),
  _Dest('體態', Icons.monitor_weight_outlined, Icons.monitor_weight),
  _Dest('運動', Icons.fitness_center_outlined, Icons.fitness_center),
  _Dest('趨勢', Icons.insights_outlined, Icons.insights),
  _Dest('AI', Icons.auto_awesome_outlined, Icons.auto_awesome),
  _Dest('我的', Icons.person_outline, Icons.person),
];

const kWorkoutTab = 3;
const kAiTab = 5;

/// Responsive frame: sidebar (NavigationRail) on wide screens, bottom
/// NavigationBar plus fixed quick actions on phones. Both share the same
/// pages and the same selected tab.
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    final view = context.watch<ViewState>();
    final wide = isWide(context);
    final tab = view.tab;

    // IndexedStack keeps each page's state (search text, scroll) alive.
    final body = IndexedStack(
      index: tab,
      children: [
        DashboardPage(onOpenAi: () => view.tab = kAiTab),
        const FoodPage(),
        const BodyPage(),
        const WorkoutPage(),
        const AnalyticsPage(),
        const AiPage(),
        const SettingsPage(),
      ],
    );

    if (wide) {
      final extended = MediaQuery.sizeOf(context).width >= 1180;
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                extended: extended,
                minExtendedWidth: 188,
                labelType: extended
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: _Logo(showName: extended),
                ),
                selectedIndex: tab,
                onDestinationSelected: (i) => view.tab = i,
                destinations: [
                  for (final d in _dests)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: Row(
          children: [
            const _Logo(showName: false, size: 28),
            const SizedBox(width: 10),
            Text(tab == 0 ? AppInfo.name : _dests[tab].label),
          ],
        ),
      ),
      body: body,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tab <= 2) const _QuickActions(),
          NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => view.tab = i,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              for (final d in _dests)
                NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Phone-only bar pinned above the navigation: the three main actions.
class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final view = context.read<ViewState>();
    // Three buttons share a phone's width: keep padding tight and labels on
    // one line so nothing wraps on narrow screens.
    const pad = EdgeInsets.symmetric(horizontal: 8);
    Widget label(String text) =>
        Text(text, maxLines: 1, softWrap: false, overflow: TextOverflow.fade);
    return Material(
      color: t.cardTheme.color,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: t.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(padding: pad),
                onPressed: () => openAddFood(context),
                icon: const Icon(Icons.restaurant, size: 18),
                label: label('新增飲食'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(padding: pad),
                onPressed: () => openAddBody(context),
                icon: const Icon(Icons.monitor_weight_outlined, size: 18),
                label: label('新增體重'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: pad),
                onPressed: () => view.tab = kAiTab,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: label('AI 分析'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.showName, this.size = 40});
  final bool showName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final mark = FoxLogo(size: size);
    if (!showName) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 10),
        Text(
          AppInfo.name,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}
