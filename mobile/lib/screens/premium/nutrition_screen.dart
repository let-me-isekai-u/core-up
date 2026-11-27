part of '../core_up_screens.dart';

/// Results first: POST /api/premium/nutrition/guidance with the saved server
/// draft (no long form). Inputs are edited only through the survey
/// ("Cập nhật thông tin"). TDEE, energy target, macros and personal menus are
/// never computed here; REE and the Day-1 basket appear only when returned.
class NutritionGuidanceScreen extends StatefulWidget {
  const NutritionGuidanceScreen({super.key});
  @override
  State<NutritionGuidanceScreen> createState() =>
      _NutritionGuidanceScreenState();
}

class _NutritionGuidanceScreenState extends State<NutritionGuidanceScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final readiness = context.read<ReadinessProvider>();
    final premium = context.read<PremiumProvider>()..clearError();
    await readiness.load();
    final body = nutritionRequestFromDraft(readiness.data);
    if (body != null && readiness.data!.nutrition.status != 'OptionalSkipped')
      await premium.requestNutrition(body);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit() async {
    await openSurvey(context, focus: SurveyFocus.nutrition);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final readiness = context.watch<ReadinessProvider>();
    final premium = context.watch<PremiumProvider>();
    final data = readiness.data;
    final result = premium.nutrition;
    final List<Widget> children;
    if (_loading && result == null) {
      children = const [SkeletonList()];
    } else if (data == null) {
      children = [
        ErrorState(
          message: readiness.error ?? 'Chưa tải được thông tin.',
          onRetry: _load,
        ),
      ];
    } else if (data.nutrition.skipped) {
      children = [
        const EmptyState(
          icon: Icons.restaurant_menu_rounded,
          art: CoreIllustration.nutrition,
          title: 'Bạn đã chọn không dùng phần dinh dưỡng',
          message:
              'Lịch tập không bị ảnh hưởng. Bạn có thể bật lại bất cứ lúc nào.',
        ),
        PrimaryButton(
          label: 'BẬT LẠI',
          icon: Icons.restaurant_menu_rounded,
          onTap: _edit,
        ),
        const SizedBox(height: 18),
        const SectionLabel('NHÓM THỰC PHẨM THAM KHẢO'),
        const FoodGroupGuide(),
      ];
    } else if (nutritionRequestFromDraft(data) == null) {
      children = [
        const EmptyState(
          icon: Icons.restaurant_menu_rounded,
          art: CoreIllustration.nutrition,
          title: 'Chưa có hướng dẫn ăn uống của bạn',
          message:
              'Đồng ý dùng dữ liệu và trả lời câu hỏi sàng lọc để xem hướng dẫn chung và giỏ nguyên liệu minh họa.',
        ),
        PrimaryButton(
          label: 'BỔ SUNG THÔNG TIN',
          icon: Icons.edit_note_rounded,
          onTap: _edit,
        ),
        const SizedBox(height: 18),
        const SectionLabel('NHÓM THỰC PHẨM THAM KHẢO'),
        const FoodGroupGuide(),
      ];
    } else if (result == null) {
      children = [
        ErrorState(
          message: premium.error ?? 'Chưa tải được hướng dẫn dinh dưỡng.',
          onRetry: _load,
        ),
      ];
    } else {
      children = _NutritionResult(
        result: result,
        readiness: data,
      ).children(context);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ăn uống hôm nay'),
        actions: [
          if (data != null && !_loading)
            TextButton(
              onPressed: _edit,
              child: const Text('Cập nhật thông tin'),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Static reference examples of food groups (not the user's portions).
class FoodGroupGuide extends StatelessWidget {
  const FoodGroupGuide({
    super.key,
    this.plantBased = false,
    this.avoided = const [],
  });
  final bool plantBased;
  final List<String> avoided;

  static String _plain(String text) {
    const from =
        'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
    const to =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    final lower = text.toLowerCase().trim();
    final buffer = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      buffer.write(i < 0 ? ch : to[i]);
    }
    return buffer.toString();
  }

  bool _allowed(String name) {
    final plain = _plain(name);
    return !avoided
        .map(_plain)
        .any((a) => a.isNotEmpty && (plain.contains(a) || a.contains(plain)));
  }

  @override
  Widget build(BuildContext context) {
    final groups = <(String, String, List<(String, String)>)>[
      (
        'Nguồn tinh bột',
        'Cung cấp năng lượng cho ngày tập và ngày nghỉ. Ưu tiên ngũ cốc nguyên hạt khi có thể.',
        [
          ('rice', 'Gạo'),
          ('corn', 'Ngô'),
          ('sweet-potato', 'Khoai'),
          ('oats', 'Yến mạch'),
        ],
      ),
      (
        'Nguồn đạm',
        'Có trong các bữa chính để hỗ trợ tập luyện đều đặn. Nấu chín kỹ, hạn chế chiên rán.',
        plantBased
            ? [('tofu', 'Đậu phụ'), ('mung-beans', 'Đậu xanh')]
            : [
                ('beef', 'Thịt bò'),
                ('chicken', 'Thịt gà'),
                ('lean-pork', 'Thịt lợn nạc'),
                ('fish', 'Cá'),
                ('egg', 'Trứng'),
                ('tofu', 'Đậu phụ'),
              ],
      ),
      (
        'Rau & trái cây',
        'WHO khuyến nghị ít nhất 400 g rau và trái cây mỗi ngày; dùng quả nguyên thay nước ép.',
        [
          ('mustard-greens', 'Cải xanh'),
          ('carrot', 'Cà rốt'),
          ('banana', 'Chuối'),
          ('orange', 'Cam'),
        ],
      ),
      (
        'Nước uống',
        'Ưu tiên nước lọc thay nước ngọt; uống thêm khi tập hoặc trời nóng.',
        [('water', 'Nước lọc')],
      ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Ví dụ tham khảo chung theo khuyến nghị dinh dưỡng phổ biến — không phải khẩu phần hay thực đơn riêng của bạn.',
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontSize: 12.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        for (final (title, body, foods) in groups)
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final (code, name) in foods.where(
                      (f) => _allowed(f.$2),
                    ))
                      SizedBox(
                        width: 64,
                        child: Column(
                          children: [
                            FoodGlyph(code, size: 48),
                            const SizedBox(height: 4),
                            Text(
                              name,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ghi chú ăn uống',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text(
                'Duy trì bữa ăn đều cả ngày tập lẫn ngày nghỉ. Dùng ít muối, ít đường; có dị ứng thì kiểm tra nhãn và thành phần.',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NutritionResult {
  const _NutritionResult({required this.result, required this.readiness});
  final NutritionGuidance result;
  final SurveyReadiness readiness;

  static String basisLabel(String basis) => switch (basis) {
    'Dry' => 'cân khô, chưa nấu',
    'RawEdiblePortion' => 'phần ăn được, cân sống',
    'EdiblePortion' => 'phần ăn được',
    _ => basis,
  };

  static String quantityLabel(IllustrativeFood food) {
    if (!food.hasQuantity) return 'Chưa có lượng mẫu';
    return food.minGrams == food.maxGrams
        ? '${food.minGrams} g'
        : '${food.minGrams}–${food.maxGrams} g';
  }

  static String slotLabel(String slot) => switch (slot) {
    'Breakfast' => 'Bữa sáng',
    'Lunch' => 'Bữa trưa',
    'Dinner' => 'Bữa tối',
    _ => slot,
  };

  static const _groups = {
    'rice': 'Tinh bột',
    'sweet-potato': 'Tinh bột',
    'lean-pork': 'Đạm',
    'fish': 'Đạm',
    'chicken': 'Đạm',
    'tofu': 'Đạm',
    'mung-beans': 'Đạm',
    'bok-choy': 'Rau',
    'winter-melon': 'Rau',
    'banana': 'Trái cây',
    'guava': 'Trái cây',
  };

  List<Widget> children(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = CoreStatusColors.of(context);
    final basket = result.foodBasket;
    final draft = readiness.nutritionDraft;
    final grouped = <String, List<IllustrativeFood>>{};
    for (final food in basket?.ingredients ?? const <IllustrativeFood>[]) {
      grouped.putIfAbsent(_groups[food.code] ?? 'Khác', () => []).add(food);
    }
    final headline = switch (result.status) {
      'NeedsProfessionalReview' => const NoticeBanner(
        'Theo câu trả lời sàng lọc, Core-Up không đưa ra ước tính. Hãy trao đổi với chuyên viên dinh dưỡng phù hợp.',
        title: 'Nên trao đổi với chuyên viên',
        tone: NoticeTone.warning,
      ),
      'InsufficientData' => NoticeBanner(
        result.missingInputs.isEmpty
            ? 'Bổ sung thông tin để xem hướng dẫn.'
            : 'Còn thiếu: ${result.missingInputs.map(readinessFieldLabel).join(', ')}.',
        title: 'Cần thêm thông tin',
        tone: NoticeTone.warning,
      ),
      _ => null,
    };
    return [
      if (headline != null) headline,
      // Energy card: REE only when returned; TDEE / target stay "Chưa có".
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'NĂNG LƯỢNG LÚC NGHỈ (REE)',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            if (result.reeKcal != null) ...[
              Text(
                '${result.reeKcal!.round()} kcal/ngày',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ước tính năng lượng cơ thể dùng khi nghỉ, không phải mức nên ăn mỗi ngày.',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                  fontSize: 13,
                ),
              ),
            ] else ...[
              const Text(
                'Chưa tính',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                readiness.reeMissingFields.isEmpty
                    ? 'REE chưa có từ máy chủ.'
                    : 'Cần thêm: ${readiness.reeMissingFields.map(readinessFieldLabel).join(', ')}. Mục này tùy chọn.',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                  fontSize: 13,
                ),
              ),
            ],
            const Divider(height: 22),
            InfoLine(
              'TDEE (tổng tiêu hao)',
              result.tdeeKcal == null
                  ? 'Chưa có'
                  : '${result.tdeeKcal!.round()} kcal',
            ),
            InfoLine(
              'Năng lượng mục tiêu',
              result.energyTargetKcal == null
                  ? 'Chưa có'
                  : '${result.energyTargetKcal!.round()} kcal',
            ),
            const InfoLine('Macro', 'Chưa có'),
          ],
        ),
      ),
      if (result.guidance.isNotEmpty) ...[
        const SizedBox(height: 6),
        const SectionLabel('GỢI Ý CHO BẠN'),
        SurfaceCard(child: BulletList(result.guidance)),
      ],
      if (result.foodBasketStatus == 'NeedsAvoidanceReview')
        const NoticeBanner(
          'Giỏ minh họa chưa có lựa chọn phù hợp với toàn bộ thực phẩm bạn cần tránh, nên Core-Up ẩn giỏ. Kiểm tra lại danh sách thực phẩm cần tránh trong "Cập nhật thông tin".',
          title: 'Cần xem lại thực phẩm cần tránh',
          tone: NoticeTone.warning,
        ),
      if (basket != null) ...[
        const SizedBox(height: 10),
        SectionLabel('GIỎ NGUYÊN LIỆU MINH HỌA — NGÀY ${basket.dayNumber}'),
        NoticeBanner(basket.disclaimer, title: 'Chỉ để minh họa'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tổng nguyên liệu cả ngày',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 2),
              Text(
                'Khối lượng theo dạng cân ghi dưới mỗi nguyên liệu.',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
              for (final entry in grouped.entries) ...[
                const SizedBox(height: 12),
                Text(
                  entry.key.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: scheme.secondary,
                  ),
                ),
                for (final food in entry.value) _FoodRow(food: food),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        const SectionLabel('BỮA TRONG NGÀY'),
        for (final meal in basket.meals)
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      switch (meal.slot) {
                        'Breakfast' => Icons.wb_twilight_rounded,
                        'Lunch' => Icons.wb_sunny_outlined,
                        _ => Icons.nights_stay_outlined,
                      },
                      color: scheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      slotLabel(meal.slot),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(meal.description, style: const TextStyle(height: 1.4)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final code in meal.ingredientCodes)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: FoodGlyph(code, size: 22),
                        label: Text(basket.ingredient(code)?.name ?? code),
                      ),
                  ],
                ),
              ],
            ),
          ),
        if (basket.substitutions.isNotEmpty) ...[
          const SizedBox(height: 6),
          const SectionLabel('CÓ THỂ THAY THẾ'),
          SurfaceCard(
            child: Column(
              children: [
                for (final sub in basket.substitutions)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        FoodGlyph(sub.replaceIngredientCode, size: 30),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.swap_horiz_rounded, size: 18),
                        ),
                        FoodGlyph(sub.alternative.code, size: 30),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${basket.ingredient(sub.replaceIngredientCode)?.name ?? sub.replaceIngredientCode} → ${sub.alternative.name}'
                            ' (${basisLabel(sub.alternative.basis)}${sub.alternative.hasQuantity ? ', ${quantityLabel(sub.alternative)}' : ''})',
                            style: const TextStyle(
                              height: 1.35,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (basket.guidance.isNotEmpty) ...[
          const SizedBox(height: 6),
          const SectionLabel('KHUYẾN NGHỊ CHUNG'),
          SurfaceCard(
            child: BulletList(basket.guidance, icon: Icons.eco_outlined),
          ),
        ],
      ],
      if (result.limits.isNotEmpty) ...[
        const SizedBox(height: 6),
        const SectionLabel('GIỚI HẠN'),
        for (final limit in result.limits)
          NoticeBanner(limit, tone: NoticeTone.warning),
      ],
      const SizedBox(height: 10),
      const SectionLabel('NHÓM THỰC PHẨM THAM KHẢO'),
      FoodGroupGuide(
        plantBased: draft?.text('preference') == 'PlantBased',
        avoided: draft?.avoidedFoods ?? const [],
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Nguồn tham khảo'),
        subtitle: Text(
          'Quy tắc ${result.ruleVersion}${basket == null ? '' : ' · ${basket.version}'}',
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          SourceList({...result.sources, ...?basket?.sources}.toList()),
        ],
      ),
      Text(
        'Không phải tư vấn điều trị. Tập Core riêng lẻ không làm giảm mỡ bụng tại chỗ.',
        style: TextStyle(color: status.rest, fontSize: 12),
      ),
    ];
  }
}

class _FoodRow extends StatelessWidget {
  const _FoodRow({required this.food});
  final IllustrativeFood food;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      label:
          '${food.name}: ${_NutritionResult.quantityLabel(food)}, ${_NutritionResult.basisLabel(food.basis)}',
      child: ExcludeSemantics(
        child: Row(
          children: [
            FoodGlyph(food.code, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    food.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    _NutritionResult.basisLabel(food.basis),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              _NutritionResult.quantityLabel(food),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: food.hasQuantity
                    ? null
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
