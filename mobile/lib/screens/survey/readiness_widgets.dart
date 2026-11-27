part of '../core_up_screens.dart';

Future<void> openSurvey(
  BuildContext context, {
  SurveyFocus focus = SurveyFocus.auto,
}) async {
  await Navigator.of(context).push(fadeRoute(SurveyScreen(focus: focus)));
  if (context.mounted) await context.read<ReadinessProvider>().load();
}

/// Loads readiness for signed-in users, reloads it when the entitlement tier
/// changes while the app is open, and shows the survey prompt at most once per
/// session (cold launch or new login). Never prompts Guests, while loading,
/// after an error, or off the Home tab.
class SurveyPromptGate extends StatefulWidget {
  const SurveyPromptGate({
    super.key,
    required this.homeActive,
    required this.child,
  });
  final bool homeActive;
  final Widget child;
  @override
  State<SurveyPromptGate> createState() => _SurveyPromptGateState();
}

class _SurveyPromptGateState extends State<SurveyPromptGate> {
  String? _requestedFor;
  bool _queued = false;

  void _sync(
    AuthProvider auth,
    EntitlementProvider entitlement,
    ReadinessProvider readiness,
  ) {
    if (!auth.isAuthenticated || readiness.loading) return;
    final tier = entitlement.loaded
        ? (entitlement.hasPremium ? 'Premium' : 'Free')
        : null;
    final key = '${auth.sessionOwner}:$tier';
    final stale =
        readiness.data == null ||
        (tier != null && readiness.data!.tier != tier);
    if (stale && _requestedFor != key) {
      _requestedFor = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !readiness.loading) readiness.load();
      });
    }
  }

  void _maybePrompt(ReadinessProvider readiness) {
    final data = readiness.data;
    if (_queued ||
        !widget.homeActive ||
        readiness.loading ||
        readiness.error != null ||
        data == null)
      return;
    if (!data.surveyIncomplete ||
        data.actionableSections.isEmpty ||
        readiness.promptAlreadyShown)
      return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _queued = false;
      if (!mounted || !widget.homeActive || readiness.promptAlreadyShown)
        return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      readiness.markPromptShown();
      final go = await showDialog<bool>(
        context: context,
        builder: (dialog) => _SurveyPromptDialog(data: data),
      );
      if (go == true && mounted) await openSurvey(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final entitlement = context.watch<EntitlementProvider>();
    final readiness = context.watch<ReadinessProvider>();
    _sync(auth, entitlement, readiness);
    if (auth.isAuthenticated) _maybePrompt(readiness);
    return widget.child;
  }
}

class _SurveyPromptDialog extends StatelessWidget {
  const _SurveyPromptDialog({required this.data});
  final SurveyReadiness data;
  @override
  Widget build(BuildContext context) {
    final warning = CoreStatusColors.of(context).warning;
    final count = data.actionableSections.length;
    return AlertDialog(
      icon: Icon(Icons.error_outline_rounded, color: warning, size: 36),
      title: const Text('Hồ sơ luyện tập chưa hoàn tất'),
      content: Text(
        data.premium
            ? 'Bổ sung $count mục để Core-Up đề xuất lịch tập phù hợp. Quyền Premium vẫn hoạt động; lịch cá nhân hóa chỉ có khi đủ thông tin.'
            : 'Trả lời bảng hỏi ngắn và xác nhận mức tập để nhận giáo trình Core chuẩn theo mức.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Để sau'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Bổ sung ngay'),
        ),
      ],
    );
  }
}

/// Persistent Home card. Amber "!" for missing answers, red shield only for a
/// safety hold; colour always comes with an icon and text.
class ReadinessBanner extends StatelessWidget {
  const ReadinessBanner({super.key});
  @override
  Widget build(BuildContext context) {
    final readiness = context.watch<ReadinessProvider>();
    final data = readiness.data;
    final status = CoreStatusColors.of(context);
    if (data == null) {
      if (readiness.error != null) {
        return SurfaceCard(
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Chưa tải được trạng thái hồ sơ luyện tập.'),
              ),
              TextButton(
                onPressed: readiness.loading ? null : readiness.load,
                child: const Text('Thử lại'),
              ),
            ],
          ),
        );
      }
      return const SkeletonBox(height: 84, radius: AppRadius.lg);
    }
    if (data.premium && data.training.needsReview) {
      return _BannerCard(
        color: status.danger,
        icon: Icons.health_and_safety_rounded,
        title: 'Lịch cá nhân hóa đang tạm dừng',
        body: data.training.warnings.isEmpty
            ? 'Có lưu ý an toàn trong câu trả lời gần đây. Hãy trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập.'
            : data.training.warnings.first,
        action: 'Xem chi tiết',
        onTap: () => openSurvey(context),
      );
    }
    final missing = data.actionableSections;
    if (missing.isNotEmpty) {
      return _BannerCard(
        color: status.warning,
        icon: Icons.error_outline_rounded,
        title: 'Hồ sơ luyện tập chưa hoàn tất',
        body: data.premium
            ? 'Bổ sung ${missing.length} mục để nhận lịch tập phù hợp.'
            : 'Trả lời bảng hỏi để nhận giáo trình Core theo mức.',
        action: 'Bổ sung ngay',
        onTap: () => openSurvey(context),
      );
    }
    if (data.premium && data.scheduledPlanNeedsReview) {
      return _BannerCard(
        color: status.warning,
        icon: Icons.event_repeat_rounded,
        title: 'Lịch tập cần xem lại',
        body:
            'Hồ sơ hoặc check-in đã thay đổi sau khi lịch được tạo. Tạo đề xuất mới để cập nhật.',
        action: 'Xem đề xuất',
        onTap: () => Navigator.of(
          context,
        ).push(fadeRoute(const TrainingProposalScreen())),
      );
    }
    return const SizedBox.shrink();
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onTap,
  });
  final Color color;
  final IconData icon;
  final String title, body, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$title. $body',
    child: SurfaceCard(
      color: color.withValues(alpha: .10),
      borderColor: color.withValues(alpha: .55),
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(body, style: const TextStyle(height: 1.4)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
              ),
              onPressed: onTap,
              child: Text(action),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Builds the nutrition request from the saved server draft. Stale height and
/// weight are omitted when the server asks for re-confirmation, as it does.
Map<String, dynamic>? nutritionRequestFromDraft(SurveyReadiness? data) {
  final draft = data?.nutritionDraft;
  if (data == null || draft == null || !draft.granted) return null;
  final inputs = Map<String, dynamic>.from(draft.inputs);
  if (data.reeMissingFields.contains('confirmCurrentMeasurements')) {
    inputs.remove('heightCm');
    inputs.remove('weightKg');
  }
  inputs.removeWhere((_, v) => v == null);
  return {...inputs, 'consentVersion': draft.consentVersion};
}
