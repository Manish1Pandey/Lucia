import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

const _tabs = [
  (icon: Icons.view_kanban_rounded, label: 'Board'),
  (icon: Icons.timer_rounded, label: 'Focus'),
  (icon: Icons.insights_rounded, label: 'Insights'),
  (icon: Icons.person_rounded, label: 'Profile'),
];

/// The frame around the four tabs: backdrop, offline banner, tab bar.
class Frame extends StatelessWidget {
  const Frame({required this.app, required this.tabs, super.key});

  final App app;
  final TabsView tabs;

  @override
  Widget build(BuildContext context) => Backdrop(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            OfflineBanner(app: app),
            Expanded(child: tabs.view),
          ],
        ),
      ),
      bottomNavigationBar: TabBarStrip(
        index: tabs.index,
        onSelect: tabs.select,
      ),
    ),
  );
}

/// Slides down while the server cannot be reached.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({required this.app, super.key});

  final App app;

  @override
  Widget build(BuildContext context) => Watch((_) {
    final offline = !app.connection.online.value;
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: offline
          ? Container(
              key: const Key('offline-banner'),
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Palette.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Palette.warning.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.wifi_off_rounded,
                    size: 18,
                    color: Palette.warning,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('Offline: showing what was last loaded.'),
                  ),
                  TextButton(
                    onPressed: () => app.board.refresh(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  });
}

/// The tab bar, with a gradient pill that slides to the chosen tab.
class TabBarStrip extends StatelessWidget {
  const TabBarStrip({required this.index, required this.onSelect, super.key});

  final int index;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    // Snack bars show above the tabs, never over them.
    return SnackClear(
      child: Container(
        decoration: const BoxDecoration(
          color: Palette.surface,
          border: Border(top: BorderSide(color: Palette.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth / _tabs.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 340),
                      curve: Curves.easeOutBack,
                      left: width * index + width * 0.22,
                      width: width * 0.56,
                      top: 8,
                      height: 4,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: Palette.gradient,
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (final (i, tab) in _tabs.indexed)
                          Expanded(
                            child: InkWell(
                              key: Key('tab-${tab.label.toLowerCase()}'),
                              onTap: () => onSelect(i),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(height: 6),
                                  AnimatedScale(
                                    scale: i == index ? 1.12 : 1,
                                    duration: const Duration(milliseconds: 220),
                                    child: Icon(
                                      tab.icon,
                                      color: i == index
                                          ? primary
                                          : Palette.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 220),
                                    style: TextStyle(
                                      fontFamily: body,
                                      fontSize: 11,
                                      fontWeight: i == index
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == index
                                          ? Palette.text
                                          : Palette.muted,
                                    ),
                                    child: Text(tab.label),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab's title row, with the search button.
class TabHeader extends StatelessWidget {
  const TabHeader({
    required this.app,
    required this.title,
    this.trailing,
    super.key,
  });

  final App app;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: GradientText(
            title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        ?trailing,
        IconButton(
          key: const Key('open-search'),
          tooltip: 'Search',
          onPressed: () => app.nav.push<void>(app.searchScreen),
          icon: const Icon(Icons.search_rounded),
        ),
      ],
    ),
  );
}
