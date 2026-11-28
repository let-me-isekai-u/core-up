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
    if (kDebugMode) {
      debugPrint(
        'Premium checkout: offer HTTP ${response.statusCode}, '
        'port ${Uri.tryParse(auth.dio.options.baseUrl)?.port}, '
        'available: ${offer.available}.',
      );
    }
    _offer = offer;
    _setOrder(auth, offer.order);
    if (offer.available && offer.order == null) await _requestOrder(auth);
  });

  Future<void> _create() => _run(_requestOrder);

  Future<void> _requestOrder(AuthProvider auth) async {
    final response = await auth.dio.post('$_payments/orders');
    if (kDebugMode) {
      debugPrint('Premium checkout: create order HTTP ${response.statusCode}.');
    }
    if (_isOwner(auth)) {
      _setOrder(
        auth,
        PremiumPaymentOrder.fromJson(Map<String, dynamic>.from(response.data)),
      );
    }
  }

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
    _leaveWhenPaid();
  }

  void _leaveWhenPaid() {
    if (!mounted || _order?.status != 'Paid') return;
    if (!context.read<EntitlementProvider>().hasPremium) return;
    if (ModalRoute.of(context)?.isCurrent == true) {
      // Pushed from openPaywall → returns true and selects the Premium tab.
      Navigator.of(context).maybePop(true);
    }
  }

  void _setOrder(AuthProvider auth, PremiumPaymentOrder? order) {
    _order = order;
    final path = order?.transfer?.qrPath ?? order?.sandboxQrPath;
    if (order?.status != 'Pending' ||
        order?.qrPayload?.isNotEmpty == true ||
        path == null ||
        path != '$_payments/orders/${order!.id}/qr') {
      _qrPath = null;
      _qr = null;
    } else if (_qrPath != path) {
      _qrPath = path;
      _qr = _loadQrImage(auth, path);
    }
  }

  Future<Uint8List> _loadQrImage(AuthProvider auth, String path) async {
    try {
      final response = await auth.dio.get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Empty payment QR image');
      }
      return Uint8List.fromList(bytes);
    } catch (error) {
      _logFailure(error);
      rethrow;
    }
  }

  void _retryQr() {
    final auth = context.read<AuthProvider>();
    if (!_isOwner(auth)) return;
    setState(() {
      _qrPath = null;
      _setOrder(auth, _order);
    });
  }

  String _clockLabel(DateTime value) {
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')} · ${vnShortDate(local)}';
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
      _logFailure(e);
      if (_isOwner(auth)) {
        _error = 'Không thể tải thông tin thanh toán. Vui lòng thử lại.';
      }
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

  void _logFailure(Object error) {
    if (!kDebugMode) return;
    if (error is DioException) {
      debugPrint(
        'Premium checkout: ${error.requestOptions.method} failed '
        '(${error.type.name}, HTTP ${error.response?.statusCode ?? '—'}).',
      );
    } else {
      debugPrint('Premium checkout: ${error.runtimeType}.');
    }
  }

  Widget _qrError({required VoidCallback retry}) => Column(
    children: [
      const Text('Chưa hiển thị được mã QR.'),
      TextButton(onPressed: _busy ? null : retry, child: const Text('Thử lại')),
    ],
  );

  Widget _qrPreview(PremiumPaymentOrder order, {required bool sandbox}) {
    final payload = order.qrPayload;
    final label = sandbox
        ? 'QR mô phỏng — không dùng chuyển khoản thật'
        : 'Quét bằng ứng dụng ngân hàng hỗ trợ VietQR';
    return Column(
      children: [
        Text(label, textAlign: TextAlign.center),
        const SizedBox(height: AppSpace.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final size = math.min(248.0, constraints.maxWidth);
            if (payload != null && payload.isNotEmpty) {
              return QrImageView(
                data: payload,
                size: size,
                padding: const EdgeInsets.all(20),
                backgroundColor: Colors.white,
                gapless: true,
                semanticsLabel: label,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                errorStateBuilder: (_, error) {
                  _logFailure(
                    error ?? const FormatException('Invalid payment QR'),
                  );
                  return _qrError(retry: _load);
                },
              );
            }
            if (_qr == null) {
              return _qrError(retry: _load);
            }
            return FutureBuilder<Uint8List>(
              future: _qr,
              builder: (context, state) {
                if (state.connectionState == ConnectionState.waiting) {
                  return const Text('Đang tải QR…');
                }
                final bytes = state.data;
                if (bytes == null) {
                  return _qrError(retry: _retryQr);
                }
                return Image.memory(
                  bytes,
                  width: size,
                  height: size,
                  semanticLabel: label,
                  errorBuilder: (_, error, _) {
                    _logFailure(error);
                    return _qrError(retry: _retryQr);
                  },
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _checkout() {
    final order = _order;
    final offer = _offer;
    if (order == null && offer == null) {
      return _error == null
          ? const SkeletonList()
          : ErrorState(message: _error!, onRetry: _load);
    }

    final transfer = order?.transfer;
    final sandbox = (order?.provider ?? offer?.mode) == 'LocalSandbox';
    final reference = order?.reference;
    final remaining =
        order?.expiresAt.difference(DateTime.now()) ?? Duration.zero;
    final active = remaining > Duration.zero;
    final seconds = active ? (remaining.inMilliseconds / 1000).ceil() : 0;
    final countdown =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final status = order?.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(switch (status) {
          'Pending' => 'Đang chờ thanh toán',
          'Paid' when sandbox => 'Đã xác nhận giao dịch mô phỏng',
          'Paid' => 'Thanh toán thành công',
          'Expired' => 'Đơn đã hết hạn',
          'NeedsReview' => 'Chưa xác nhận được thanh toán',
          'Cancelled' => 'Đơn đã hủy',
          'Failed' => 'Thanh toán chưa thành công',
          _ when offer?.available != true =>
            'Thanh toán tạm thời chưa khả dụng',
          _ => 'Nâng cấp Core-Up Premium',
        }, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpace.sm),
        if (status == 'Pending')
          Text(
            seconds > 0
                ? 'Thời gian còn lại $countdown'
                : 'Đã hết thời gian. Đang kiểm tra trạng thái đơn.',
          ),
        if (status == 'NeedsReview')
          const Text(
            'Nếu đã chuyển khoản, hãy giữ mã đơn và tránh chuyển thêm.',
          ),
        if (status == 'Expired')
          const Text(
            'Nếu đã chuyển khoản, hãy kiểm tra lại trạng thái đơn trước khi tạo đơn mới.',
          ),
        if (status == 'Paid')
          Text(
            sandbox
                ? 'Quyền Premium đã được cập nhật sau khi xác nhận giao dịch mô phỏng.'
                : 'Quyền Premium đã được cập nhật.',
          ),
        if (sandbox && status == 'Pending' && order != null && active) ...[
          const SizedBox(height: AppSpace.md),
          _qrPreview(order, sandbox: true),
          Text('Giá trị mô phỏng ${_vnd(order.amount)}'),
          ListTile(
            title: const Text('Hạn đơn'),
            subtitle: Text(_clockLabel(order.expiresAt)),
          ),
          ListTile(
            title: const Text('Mã đơn'),
            subtitle: Text(order.id),
            trailing: IconButton(
              tooltip: 'Sao chép mã đơn',
              onPressed: () => _copy(order.id),
              icon: const Icon(Icons.copy),
            ),
          ),
        ],
        if (status == 'Pending' &&
            transfer != null &&
            reference != null &&
            active) ...[
          const SizedBox(height: AppSpace.md),
          _qrPreview(order!, sandbox: false),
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
            subtitle: Text(_vnd(order.amount)),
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
          ListTile(title: const Text('Mã đơn'), subtitle: Text(order.id)),
          ListTile(
            title: const Text('Hạn đơn'),
            subtitle: Text(_clockLabel(order.expiresAt)),
          ),
          const NoticeBanner(
            'Giữ nguyên số tiền và nội dung chuyển khoản. Premium sẽ được cập nhật '
            'khi thanh toán được xác nhận.',
          ),
        ] else if (order != null && reference != null)
          ListTile(
            title: const Text('Mã CUP'),
            subtitle: Text(reference),
            trailing: IconButton(
              tooltip: 'Sao chép mã CUP',
              onPressed: () => _copy(reference),
              icon: const Icon(Icons.copy),
            ),
          ),
        if (status == 'Pending' || status == 'Expired')
          OutlinedButton(
            onPressed: _busy ? null : _reconcile,
            child: Text(_error == null ? 'Kiểm tra trạng thái' : 'Thử lại'),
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
          if (offer!.amount case final amount?)
            Text('${_vnd(amount)} · quyền Premium trong ${offer.days} ngày'),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: Text(_error == null ? 'Tạo đơn thanh toán' : 'Thử lại'),
          ),
        ] else if (status == null) ...[
          const Text('Vui lòng thử lại sau.'),
          OutlinedButton(
            onPressed: _busy ? null : _load,
            child: const Text('Thử lại'),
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
