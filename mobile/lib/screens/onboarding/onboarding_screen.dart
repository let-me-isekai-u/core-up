import 'package:flutter/material.dart';

import '../../core/storage/local_storage_service.dart';
import '../../widgets/art/coreup_art.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.destinationBuilder});
  final WidgetBuilder destinationBuilder;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  var _page = 0;
  var _finishing = false;

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await LocalStorageService().markOnboardingSeen();
    } finally {
      _finishing = false;
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: widget.destinationBuilder),
      (_) => false,
    );
  }

  void _next() {
    if (_page == 2) {
      _finish();
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(_page + 1);
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _finish,
                  child: const Text('Bỏ qua'),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _controller,
                  onPageChanged: (value) => setState(() => _page = value),
                  children: const [
                    _OnboardingPage(
                      title: 'Bắt đầu theo cách của bạn',
                      description:
                          'Guest tập giáo trình Core Beginner cố định. Tài khoản Free có questionnaire và chọn mức Dễ/Vừa/Khó.',
                      visual: _ArtVisual(
                        CoreIllustration.levels,
                        'Ba bậc Dễ, Vừa, Khó',
                      ),
                    ),
                    _OnboardingPage(
                      title: 'Giáo trình chuẩn theo mức',
                      description:
                          'Đăng nhập, trả lời 7 câu hỏi và xác nhận mức tập để nhận giáo trình Core chuẩn. Số đo cơ thể là tùy chọn.',
                      visual: _ArtVisual(
                        CoreIllustration.plan,
                        'Danh sách giáo trình theo mức',
                      ),
                    ),
                    _OnboardingPage(
                      title: 'Theo dõi từng bước tiến bộ',
                      description:
                          'Lưu lịch sử, tổng thời gian và chuỗi ngày tập. Bạn có thể cập nhật số đo mỗi tháng hoặc để sau.',
                      visual: _ArtVisual(
                        CoreIllustration.progress,
                        'Biểu đồ tiến độ đi lên',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _Indicator(activeIndex: _page),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    _page == 2 ? 'Bắt đầu' : 'Tiếp tục',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({
    required this.title,
    required this.description,
    required this.visual,
  });
  final String title;
  final String description;
  final Widget visual;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: (constraints.maxHeight * .6).clamp(0.0, 280.0),
              child: visual,
            ),
            const SizedBox(height: 34),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 29,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 16,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Custom Core-Up vector illustration that scales with the available page area.
class _ArtVisual extends StatelessWidget {
  const _ArtVisual(this.kind, this.label);
  final CoreIllustration kind;
  final String label;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = constraints.biggest.shortestSide.clamp(0.0, 280.0);
      return Center(
        child: CoreUpIllustration(kind, size: side, semanticLabel: label),
      );
    },
  );
}

class _Indicator extends StatelessWidget {
  const _Indicator({required this.activeIndex});
  final int activeIndex;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: List.generate(
      3,
      (index) => AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOut,
        width: activeIndex == index ? 28 : 8,
        height: 8,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: activeIndex == index
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    ),
  );
}
