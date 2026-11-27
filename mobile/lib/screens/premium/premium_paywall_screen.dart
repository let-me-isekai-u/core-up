part of '../core_up_screens.dart';

class PremiumPaywallScreen extends StatelessWidget {
  const PremiumPaywallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final entitlement = context.watch<EntitlementProvider>();
    if (!auth.isAuthenticated || entitlement.hasPremium) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            (!auth.isAuthenticated || entitlement.hasPremium)) {
          Navigator.of(context).maybePop();
        }
      });
      return const SizedBox.shrink();
    }

    final Widget content;
    if (_canShowPremiumOffer(entitlement)) {
      content = const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: CoreUpIllustration(CoreIllustration.calendar, size: 134),
          ),
          SizedBox(height: AppSpace.lg),
          Text(
            'Dùng thử Premium miễn phí 1 tháng',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: AppSpace.sm),
          Text(
            'Chương trình dùng thử hiện chưa mở. Bạn vẫn có thể tiếp tục tập với Free.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, height: 1.4),
          ),
          SizedBox(height: AppSpace.xxl),
          SurfaceCard(child: PremiumBenefitList()),
        ],
      );
    } else if (entitlement.error != null) {
      content = ErrorState(
        message: entitlement.error!,
        onRetry: entitlement.refresh,
      );
    } else {
      content = const SkeletonList();
    }

    return Theme(
      data: AppTheme.dark,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.background,
            title: const Text('Core-Up Premium'),
            leading: IconButton(
              tooltip: 'Đóng giới thiệu Premium',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [content],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
