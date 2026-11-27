part of '../core_up_screens.dart';

class ThemeSettingsScreen extends StatelessWidget {
  const ThemeSettingsScreen({super.key});

  Future<void> _select(BuildContext context, ThemeMode mode) async {
    final saved = await context.read<ThemeProvider>().select(mode);
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa lưu được chủ đề. Vui lòng thử lại.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<ThemeProvider>();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Chủ đề')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Giao diện của bạn',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Text(
            'Chọn phong cách bạn thấy thoải mái. Lựa chọn được lưu trên thiết bị này.',
            style: TextStyle(color: colors.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 28),
          _ThemeOption(
            mode: ThemeMode.dark,
            title: 'Dark',
            subtitle: 'Tối · Tập trung và dịu mắt',
            selected: appearance.mode == ThemeMode.dark,
            onTap: appearance.saving
                ? null
                : () => _select(context, ThemeMode.dark),
          ),
          const SizedBox(height: 16),
          _ThemeOption(
            mode: ThemeMode.light,
            title: 'Light',
            subtitle: 'Sáng · Nhẹ nhàng và rõ ràng',
            selected: appearance.mode == ThemeMode.light,
            onTap: appearance.saving
                ? null
                : () => _select(context, ThemeMode.light),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 20,
                color: colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Áp dụng cho toàn bộ ứng dụng',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemeSettingsTile extends StatelessWidget {
  const _ThemeSettingsTile();
  @override
  Widget build(BuildContext context) {
    final dark = context.watch<ThemeProvider>().mode == ThemeMode.dark;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
      ),
      title: const Text('Chủ đề'),
      subtitle: Text(dark ? 'Dark · Tối' : 'Light · Sáng'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () =>
          Navigator.of(context).push(fadeRoute(const ThemeSettingsScreen())),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.mode,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });
  final ThemeMode mode;
  final String title, subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = mode == ThemeMode.dark;
    final previewBackground = dark
        ? const Color(0xff070b12)
        : const Color(0xffedf3fc);
    final previewSurface = dark ? const Color(0xff162130) : Colors.white;
    final previewInk = dark ? const Color(0xffa7b0be) : const Color(0xff66758b);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 76,
                    height: 94,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: previewBackground,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(width: 26, height: 5, color: previewInk),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: previewSurface,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.fitness_center_rounded,
                              size: 23,
                              color: const Color(0xff147bff),
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Container(
                          height: 8,
                          decoration: BoxDecoration(
                            color: const Color(0xff147bff),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
