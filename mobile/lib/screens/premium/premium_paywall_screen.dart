part of '../core_up_screens.dart';

class PremiumPaywallScreen extends StatefulWidget {
  const PremiumPaywallScreen({super.key});

  @override
  State<PremiumPaywallScreen> createState() => _PremiumPaywallScreenState();
}

class _PremiumPaywallScreenState extends State<PremiumPaywallScreen>
    with WidgetsBindingObserver {
  static const _payments = '/api/premium/payments';
  static const _interval = Duration(seconds: 10);
  PremiumPaymentOffer? _offer;
  PremiumPaymentOrder? _order;
  String? _qrPath;
  Future<Uint8List>? _qr;
  Timer? _clock;
  DateTime _nextCheck = DateTime.now();
  String? _error;
  bool _busy = false, _foreground = true;
  late final String? _owner;

  @override
  void initState() {
    super.initState();
    _owner = context.read<AuthProvider>().sessionOwner;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_foreground ||
          !mounted ||
          _order?.status != 'Pending' ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      setState(() {});
      if (!_busy && !DateTime.now().isBefore(_nextCheck)) _reconcile();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground &&
        mounted &&
        _order?.status == 'Pending' &&
        ModalRoute.of(context)?.isCurrent == true) {
      _reconcile();
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isOwner(AuthProvider auth) =>
      mounted &&
      _owner != null &&
      _owner == auth.sessionOwner &&
      auth.isAuthenticated;

  Future<void> _load() => _run((auth) async {
    final response = await auth.dio.get('$_payments/offer');
    if (!_isOwner(auth)) return;
    final offer = PremiumPaymentOffer.fromJson(
      Map<String, dynamic>.from(response.data),
    );
    _offer = offer;
    _setOrder(auth, offer.order);
  });

  Future<void> _create() => _run((auth) async {
    final response = await auth.dio.post('$_payments/orders');
    if (_isOwner(auth)) {
      _setOrder(
        auth,
        PremiumPaymentOrder.fromJson(Map<String, dynamic>.from(response.data)),
      );
    }
  });

  Future<void> _reconcile() async {
    final order = _order;
    if (order == null) return;
    await _run((auth) async {
      final response = await auth.dio.post(
        '$_payments/orders/${order.id}/reconcile',
      );
      if (!_isOwner(auth)) return;
      _setOrder(
        auth,
        PremiumPaymentOrder.fromJson(Map<String, dynamic>.from(response.data)),
      );
      if (_order!.status == 'Paid') await _refreshPremium();
    });
  }

  void _setOrder(AuthProvider auth, PremiumPaymentOrder? order) {
    _order = order;
    final path = order?.transfer?.qrPath ?? order?.sandboxQrPath;
    if (order?.status != 'Pending' ||
        path == null ||
        path != '$_payments/orders/${order!.id}/qr') {
      _qrPath = null;
      _qr = null;
    } else if (_qrPath != path) {
      _qrPath = path;
      _qr = auth.dio
          .get<List<int>>(
            path,
            options: Options(responseType: ResponseType.bytes),
          )
          .then(
            (response) => Uint8List.fromList(response.data!),
            onError: (Object _) => Uint8List(0),
          );
    }
  }

  String _vnd(int amount) =>
      '${NumberFormat.decimalPattern('vi_VN').format(amount)} ₫';

  Future<void> _refreshPremium() async {
    final entitlement = context.read<EntitlementProvider>();
    final readiness = context.read<ReadinessProvider>();
    final premium = context.read<PremiumProvider>();
    await entitlement.refresh();
    if (!mounted || !entitlement.hasPremium) return;
    await readiness.load();
    if (mounted) await premium.loadCoachSchedule(refreshAfterChange: true);
  }

  Future<void> _run(Future<void> Function(AuthProvider) action) async {
    final auth = context.read<AuthProvider>();
    if (_busy || !_isOwner(auth)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(auth);
    } catch (e) {
      if (_isOwner(auth)) _error = auth.message(e);
    } finally {
      if (_isOwner(auth)) {
        _nextCheck = DateTime.now().add(_interval);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã sao chép')));
    }
  }

  Widget _qrPreview({required bool sandbox}) => Center(
    child: FutureBuilder<Uint8List>(
      future: _qr,
      builder: (context, state) {
        if (state.data?.isNotEmpty == true) {
          return Image.memory(
            state.data!,
            width: 220,
            height: 220,
            semanticLabel: sandbox
                ? 'Mã QR mô phỏng Core-Up'
                : 'Mã QR cho đơn thanh toán TPBank',
            errorBuilder: (_, _, _) => const Text('Không đọc được mã QR.'),
          );
        }
        return Text(
          state.connectionState == ConnectionState.waiting
              ? 'Đang tải QR…'
              : 'Không tải được QR.',
        );
      },
    ),
  );

  Widget _checkout() {
    final order = _order;
    final offer = _offer;
    if (order == null && offer == null) {
      return _error == null
          ? const SkeletonList()
          : ErrorState(message: _error!, onRetry: _load);
    }

    final transfer = order?.transfer;
    final sandbox = offer?.mode == 'LocalSandbox';
    final reference = order?.reference;
    final remaining =
        order?.expiresAt.difference(DateTime.now()).inSeconds ?? 0;
    final seconds = math.max(0, remaining);
    final countdown =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final status = order?.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sandbox) const Text('Môi trường kiểm thử. Không chuyển tiền thật.'),
        Text(switch (status) {
          'Pending' => 'Đang chờ thanh toán',
          'Paid' when sandbox => 'Đã xác nhận sandbox',
          'Paid' => 'Đã xác nhận thanh toán',
          'Expired' => 'Đơn đã hết hạn',
          'NeedsReview' => 'Giao dịch cần đối soát',
          'Cancelled' => 'Đơn đã hủy',
          'Failed' => 'Thanh toán chưa thành công',
          _ => 'Nâng cấp Core-Up Premium',
        }, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpace.sm),
        if (status == 'Pending')
          Text(
            seconds > 0
                ? 'Thời gian còn lại $countdown. Core-Up sẽ cập nhật sau khi đối chiếu giao dịch.'
                : 'Đang tải trạng thái đơn khi hết thời gian thanh toán.',
          ),
        if (status == 'NeedsReview')
          const Text(
            'Đơn đang chờ đối soát. Nếu đã chuyển khoản, hãy giữ mã đơn và tránh chuyển thêm.',
          ),
        if (status == 'Expired')
          const Text(
            'Nếu đã chuyển khoản, hãy kiểm tra lại trạng thái đơn trước khi tạo đơn mới.',
          ),
        if (status == 'Paid')
          Text(
            sandbox
                ? 'Backend đã xác nhận giao dịch mô phỏng và cấp Premium cho tài khoản thử nghiệm.'
                : 'Backend đã xác nhận giao dịch. Quyền Premium đã được cập nhật.',
          ),
        if (sandbox && status == 'Pending' && order != null && seconds > 0) ...[
          const SizedBox(height: AppSpace.md),
          if (order.sandboxQrPath != null) _qrPreview(sandbox: true),
          Text('Giá trị mô phỏng ${_vnd(order.amount)}'),
          ListTile(
            title: const Text('ID đơn sandbox'),
            subtitle: Text(order.id),
            trailing: IconButton(
              tooltip: 'Sao chép ID đơn sandbox',
              onPressed: () => _copy(order.id),
              icon: const Icon(Icons.copy),
            ),
          ),
        ],
        if (status == 'Pending' &&
            transfer != null &&
            reference != null &&
            seconds > 0) ...[
          const SizedBox(height: AppSpace.md),
          _qrPreview(sandbox: false),
          ListTile(
            title: Text(transfer.bank),
            subtitle: Text(transfer.accountName),
          ),
          ListTile(
            title: const Text('Số tài khoản'),
            subtitle: Text(transfer.account),
            trailing: IconButton(
              tooltip: 'Sao chép số tài khoản',
              onPressed: () => _copy(transfer.account),
              icon: const Icon(Icons.copy),
            ),
          ),
          ListTile(
            title: const Text('Số tiền'),
            subtitle: Text(_vnd(order!.amount)),
            trailing: IconButton(
              tooltip: 'Sao chép số tiền',
              onPressed: () => _copy(order.amount.toString()),
              icon: const Icon(Icons.copy),
            ),
          ),
          ListTile(
            title: const Text('Nội dung chuyển khoản'),
            subtitle: Text(reference),
            trailing: IconButton(
              tooltip: 'Sao chép nội dung chuyển khoản',
              onPressed: () => _copy(reference),
              icon: const Icon(Icons.copy),
            ),
          ),
        ] else if (order != null && reference != null)
          ListTile(
            title: const Text('Mã đối soát'),
            subtitle: Text(reference),
            trailing: IconButton(
              tooltip: 'Sao chép mã đối soát',
              onPressed: () => _copy(reference),
              icon: const Icon(Icons.copy),
            ),
          ),
        if (status == 'Pending' || status == 'Expired')
          OutlinedButton(
            onPressed: _busy ? null : _reconcile,
            child: const Text('Kiểm tra trạng thái'),
          ),
        if (status == 'Paid')
          FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    await _run((_) => _refreshPremium());
                    if (mounted &&
                        context.read<EntitlementProvider>().hasPremium) {
                      Navigator.of(context).pop(true);
                    }
                  },
            child: const Text('Vào Premium'),
          ),
        if (offer?.available == true &&
            (status == null ||
                status == 'Expired' ||
                status == 'Cancelled' ||
                status == 'Failed')) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            '${_vnd(offer!.amount!)} · quyền Premium trong ${offer.days} ngày',
          ),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: const Text('Tạo đơn thanh toán'),
          ),
        ] else if (status == null) ...[
          if (offer?.amount != null && offer?.days != null)
            Text(
              'Gói thử nghiệm ${_vnd(offer!.amount!)} · Premium ${offer.days} ngày',
            ),
          const Text(
            'Thanh toán Premium hiện chưa mở. Bạn vẫn có thể tiếp tục tập với Free.',
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.sm),
          Text(_error!),
        ],
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: AppSpace.xxl),
        const SurfaceCard(child: PremiumBenefitList()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final entitlement = context.watch<EntitlementProvider>();
    if (!_isOwner(auth) || entitlement.hasPremium && _order?.status != 'Paid') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).maybePop();
        }
      });
      return const SizedBox.shrink();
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
                  children: [_checkout()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
