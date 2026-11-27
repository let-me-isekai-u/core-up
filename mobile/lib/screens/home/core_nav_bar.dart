part of '../core_up_screens.dart';

@immutable
class CoreNavItem {
  const CoreNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
  final IconData icon, activeIcon;
  final String label;
}

/// Floating capsule bottom navigation: rounded, softly shadowed, with a
/// gradient pill behind the active tab. Inactive tabs keep icon + label so
/// they stay readable. Respects the home indicator, text scaling and
/// reduce-motion; tab state itself is owned by ShellScreen.
class CoreNavBar extends StatelessWidget {
  const CoreNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });
  final List<CoreNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottom > 0 ? bottom : 12),
      child: Container(
        decoration: BoxDecoration(
          color: dark ? const Color(0xff101a29) : Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: dark ? .9 : .7),
          ),
          boxShadow: [
            BoxShadow(
              color: dark
                  ? Colors.black.withValues(alpha: .45)
                  : scheme.primary.withValues(alpha: .14),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _CoreNavButton(
                  item: items[i],
                  active: i == selectedIndex,
                  position: '${i + 1}/${items.length}',
                  onTap: () {
                    if (i != selectedIndex) HapticFeedback.selectionClick();
                    onSelected(i);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CoreNavButton extends StatelessWidget {
  const _CoreNavButton({
    required this.item,
    required this.active,
    required this.position,
    required this.onTap,
  });
  final CoreNavItem item;
  final bool active;
  final String position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = motion(context, 260);
    final fg = active ? Colors.white : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: active,
      label: '${item.label}, tab $position',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: active
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [scheme.secondary, scheme.primary],
                  )
                : null,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: .35),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                duration: duration,
                scale: active ? 1.1 : 1,
                child: Icon(
                  active ? item.activeIcon : item.icon,
                  color: fg,
                  size: 24,
                ),
              ),
              const SizedBox(height: 3),
              // Large text scales down inside the pill instead of overflowing.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: fg,
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
