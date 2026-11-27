part of '../core_up_screens.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.read<AuthProvider>().isAuthenticated) {
        final profile = context.read<ProfileProvider>();
        if (!profile.loading &&
            profile.data == null &&
            !profile.missing &&
            profile.error == null) {
          profile.load();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = context.watch<AuthProvider>().isAuthenticated;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const ScreenHeader('Hồ sơ'),
          if (signedIn) ..._authenticated(context) else ..._guest(context),
        ],
      ),
    );
  }

  List<Widget> _guest(BuildContext context) => [
    SurfaceCard(
      child: Column(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
            child: Icon(
              Icons.person_outline_rounded,
              size: 34,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Bạn đang dùng chế độ khách',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Tập nhanh thoải mái, không cần tạo tài khoản.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: 'ĐĂNG NHẬP', onTap: () => openLogin(context)),
        ],
      ),
    ),
    const SizedBox(height: 14),
    const SectionLabel('KHI ĐĂNG NHẬP BẠN CÓ THỂ'),
    const SurfaceCard(
      child: Column(
        children: [
          BenefitLine('Giáo trình chuẩn theo mức'),
          BenefitLine('Lưu lịch sử tập'),
          BenefitLine('Theo dõi cân nặng'),
          BenefitLine('Xem tiến độ qua từng tuần'),
        ],
      ),
    ),
    const SizedBox(height: 14),
    const SectionLabel('CÀI ĐẶT'),
    SurfaceCard(
      child: Column(
        children: [
          const _ThemeSettingsTile(),
          const _WorkoutSoundTile(),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('Giới thiệu'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'Core-Up',
              applicationIcon: const CoreUpAppLogo(size: 44),
              children: const [
                Text(
                  'Ứng dụng tập Core cho người mới: giáo trình chuẩn theo mức, theo dõi tiến độ và lịch phục hồi. '
                  'Tập Core không phải phương pháp giảm mỡ bụng tại chỗ và không thay thế tư vấn y tế.',
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _authenticated(BuildContext context) {
    final profile = context.watch<ProfileProvider>().data;
    final entitlement = context.watch<EntitlementProvider>();
    final premium = entitlement.hasPremium;
    return [
      SurfaceCard(
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: Icon(Icons.person_rounded, size: 30, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatDisplayName(
                      profile?['fullName']?.toString() ?? 'Đang tải…',
                    ),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${localizeValue((profile?['goal'] ?? '').toString())} • ${localizeValue((profile?['fitnessLevel'] ?? '').toString())}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                fadeRoute(const SurveyScreen(focus: SurveyFocus.assessment)),
              ),
              child: const Text('Mức tập'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      ListTile(
        leading: const Icon(Icons.assignment_ind_outlined),
        title: const Text('Hồ sơ luyện tập'),
        subtitle: Text(switch (context
            .watch<ReadinessProvider>()
            .data
            ?.actionableSections
            .length) {
          null => 'Khả năng tập, lịch rảnh, phục hồi và dinh dưỡng',
          0 => 'Đã đủ thông tin · chạm để cập nhật',
          final n => 'Còn $n mục cần bổ sung',
        }),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => openSurvey(context),
      ),
      if (premium || _canShowPremiumOffer(entitlement))
        ListTile(
          leading: Icon(
            Icons.workspace_premium_outlined,
            color: CoreStatusColors.of(context).premium,
          ),
          title: Text(premium ? 'Premium đang hoạt động' : 'Nâng cấp Premium'),
          subtitle: Text(
            premium
                ? 'Mở lịch tập, check-in và dinh dưỡng'
                : 'Xem quyền lợi và chương trình dùng thử',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: premium
              ? () => ShellTabs.maybeOf(context)?.select(shellPremiumTab)
              : () => openPaywall(context),
        ),
      ListTile(
        leading: const Icon(Icons.link_rounded),
        title: const Text('Liên kết Google'),
        subtitle: const Text('Xác nhận mật khẩu Core-Up và Google cùng email'),
        onTap: () => _linkGoogleAccount(context),
      ),
      const BodyMeasurementsCard(),
      const SizedBox(height: 14),
      const SectionLabel('MỤC TIÊU'),
      SurfaceCard(
        child: InfoLine(
          'Cân nặng mục tiêu',
          profile?['targetWeightKg'] == null
              ? '—'
              : '${profile!['targetWeightKg']} kg',
        ),
      ),
      const SizedBox(height: 14),
      const SectionLabel('CÀI ĐẶT'),
      SurfaceCard(
        child: Column(
          children: [
            const _ThemeSettingsTile(),
            const _WorkoutSoundTile(),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.security_outlined),
              title: const Text('Bảo mật'),
              subtitle: const Text('Đổi mật khẩu'),
              onTap: () => Navigator.of(
                context,
              ).push(fadeRoute(const ChangePasswordScreen())),
            ),
            if (context.watch<AuthProvider>().needsEmailVerification)
              ListTile(
                title: const Text('Xác minh email'),
                onTap: () => Navigator.of(
                  context,
                ).push(fadeRoute(const EmailVerificationScreen())),
              ),
          ],
        ),
      ),

      TextButton.icon(
        onPressed: () async {
          await context.read<AuthProvider>().logout();
          if (!context.mounted) return;
          Navigator.of(
            context,
          ).pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
        },
        icon: Icon(
          Icons.logout_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        label: Text(
          'Đăng xuất',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    ];
  }
}

class BenefitLine extends StatelessWidget {
  const BenefitLine(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Icon(
          Icons.check_circle_rounded,
          size: 20,
          color: Theme.of(context).colorScheme.secondary,
        ),
        const SizedBox(width: 10),
        Text(text),
      ],
    ),
  );
}

/// Device-only setting; defaults on and still follows silent mode/volume.
class _WorkoutSoundTile extends StatelessWidget {
  const _WorkoutSoundTile();
  @override
  Widget build(BuildContext context) {
    // Nullable lookup: screens pumped without the app-level provider still build.
    final settings = context.watch<WorkoutSoundSettings?>();
    if (settings == null) return const SizedBox.shrink();
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.volume_up_outlined),
      title: const Text('Âm thanh tập luyện'),
      subtitle: const Text(
        'Báo khi bắt đầu buổi và hoàn thành hiệp. Theo chế độ im lặng và âm lượng máy.',
      ),
      value: settings.enabled,
      onChanged: settings.setEnabled,
    );
  }
}
