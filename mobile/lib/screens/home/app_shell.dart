part of '../core_up_screens.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key, this.initialTab = 0, this.homeLoaded = false});

  final int initialTab;
  final bool homeLoaded;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

/// Lets nested widgets (e.g. a Home card) switch the bottom tab.
class ShellTabs extends InheritedWidget {
  const ShellTabs({super.key, required this.select, required super.child});
  final ValueChanged<int> select;

  static ShellTabs? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellTabs>();

  @override
  bool updateShouldNotify(ShellTabs oldWidget) => false;
}

const shellPremiumTab = 2;

class _ShellScreenState extends State<ShellScreen> {
  static const _destinations = [
    CoreNavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Trang chủ',
    ),
    CoreNavItem(
      icon: Icons.show_chart_rounded,
      activeIcon: Icons.insights_rounded,
      label: 'Tiến độ',
    ),
    CoreNavItem(
      icon: Icons.workspace_premium_outlined,
      activeIcon: Icons.workspace_premium_rounded,
      label: 'Premium',
    ),
    CoreNavItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Cá nhân',
    ),
  ];
  late var _tab = widget.initialTab;

  void _select(int tab) {
    if (tab == shellPremiumTab &&
        !context.read<AuthProvider>().isAuthenticated) {
      return;
    }
    if (tab != _tab) setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = context.watch<AuthProvider>().isAuthenticated;
    final tabs = signedIn ? const [0, 1, shellPremiumTab, 3] : const [0, 1, 3];
    final active = tabs.contains(_tab) ? _tab : 0;
    return Scaffold(
      body: ShellTabs(
        select: _select,
        child: SurveyPromptGate(
          homeActive: active == 0,
          child: IndexedStack(
            index: active,
            children: [
              HomeScreen(initialDataLoaded: widget.homeLoaded),
              ProgressScreen(initialDataLoaded: widget.homeLoaded),
              if (signedIn)
                const PremiumHubScreen()
              else
                const SizedBox.shrink(),
              const ProfileScreen(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: CoreNavBar(
        selectedIndex: tabs.indexOf(active),
        onSelected: (index) => _select(tabs[index]),
        items: [for (final tab in tabs) _destinations[tab]],
      ),
    );
  }
}
