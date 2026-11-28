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
  final _liveOrder = ValueNotifier<PremiumPaymentOrder?>(null);
  bool _popupOpen = false;
  String? _autoOpenedFor; // order id whose QR popup was opened automatically

  // Receiving account shown on the QR card (same as
  // Payment__BankTransferReceivingAccount in .env). Backend transfer
  // instructions take precedence when present.
  static const _receivingAccount = '56050702705';

  /// Polling continues while this page or its QR popup is on top.
  bool get _visible =>
      _popupOpen || ModalRoute.of(context)?.isCurrent == true;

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
          !_visible)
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
        _visible) {
      _reconcile();
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _liveOrder.dispose();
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
    _liveOrder.value = order;
    if (order != null &&
        order.status == 'Pending' &&
        order.expiresAt.isAfter(DateTime.now()) &&
        _autoOpenedFor != order.id) {
      _autoOpenedFor = order.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openQrPopup());
    }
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
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Chưa hiển thị được mã QR.',
        style: TextStyle(color: Color(0xff3b2a63)),
      ),
      TextButton(onPressed: _busy ? null : retry, child: const Text('Thử lại')),
    ],
  );

  /// The QR exactly as issued by the backend for this order.
  Widget _qrCode(PremiumPaymentOrder order, double size, String label) {
    final payload = order.qrPayload;
    if (payload != null && payload.isNotEmpty) {
      return QrImageView(
        data: payload,
        size: size,
        padding: EdgeInsets.zero,
        backgroundColor: Colors.white,
        gapless: true,
        semanticsLabel: label,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        errorStateBuilder: (_, error) {
          _logFailure(error ?? const FormatException('Invalid payment QR'));
          return _qrError(retry: _load);
        },
      );
    }
    if (_qr == null) return _qrError(retry: _load);
    return FutureBuilder<Uint8List>(
      future: _qr,
      builder: (context, state) {
        if (state.connectionState == ConnectionState.waiting) {
          return SizedBox.square(
            dimension: size,
            child: const Center(child: CircularProgressIndicator()),
          );
        }
        final bytes = state.data;
        if (bytes == null) return _qrError(retry: _retryQr);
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
  }

  Future<void> _openQrPopup() async {
    final order = _order;
    if (!mounted ||
        _popupOpen ||
        order == null ||
        order.status != 'Pending' ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() => _popupOpen = true);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: .72),
      builder: (_) => _PaymentQrPopup(
        order: _liveOrder,
        accountNumber: order.transfer?.account ?? _receivingAccount,
        qr: _qrCode,
      ),
    );
    if (!mounted) return;
    setState(() => _popupOpen = false);
    if (_order?.status == 'Paid') {
      _leaveWhenPaid();
    } else if (_order?.status == 'Pending' &&
        !_order!.expiresAt.isAfter(DateTime.now())) {
      _reconcile(); // countdown ended: fetch the final order state
    }
  }

  Widget _checkout() {
    final order = _order;
    final offer = _offer;
    if (order == null && offer == null) {
      return _error == null
          ? const SkeletonList()
          : ErrorState(message: _error!, onRetry: _load);
    }

    final remaining =
        order?.expiresAt.difference(DateTime.now()) ?? Duration.zero;
    final active = remaining > Duration.zero;
    final seconds = active ? (remaining.inMilliseconds / 1000).ceil() : 0;
    final countdown =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final status = order?.status;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(switch (status) {
          'Pending' => 'Đang chờ thanh toán',
          'Paid' => 'Thanh toán thành công',
          'Expired' => 'Đơn đã hết hạn',
          'NeedsReview' => 'Đang xác nhận thanh toán',
          'Cancelled' => 'Đơn đã hủy',
          'Failed' => 'Thanh toán chưa thành công',
          _ => 'Nâng cấp Core-Up Premium',
        }, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpace.sm),
        if (status == 'Pending' && order != null) ...[
          Text(
            seconds > 0
                ? '${_vnd(order.amount)} · Thời gian còn lại $countdown'
                : 'Đang cập nhật trạng thái đơn…',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: AppSpace.lg),
          if (active)
            FilledButton.icon(
              onPressed: _popupOpen ? null : _openQrPopup,
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('Mở mã QR thanh toán'),
            ),
        ],
        if (status == 'NeedsReview')
          Text(
            'Core-Up đang đối chiếu giao dịch của bạn. Vui lòng không chuyển thêm.',
            style: TextStyle(color: muted),
          ),
        if (status == 'Expired')
          Text(
            'Nếu bạn đã chuyển khoản, hãy kiểm tra lại trạng thái trước khi tạo đơn mới.',
            style: TextStyle(color: muted),
          ),
        if (status == 'Paid')
          Text('Quyền Premium đã được cập nhật.', style: TextStyle(color: muted)),
        if (status == 'Pending' || status == 'Expired') ...[
          const SizedBox(height: AppSpace.sm),
          OutlinedButton(
            onPressed: _busy ? null : _reconcile,
            child: Text(_error == null ? 'Kiểm tra trạng thái' : 'Thử lại'),
          ),
        ],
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
          const SizedBox(height: AppSpace.sm),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: Text(_error == null ? 'Thanh toán bằng mã QR' : 'Thử lại'),
          ),
        ] else if (status == null) ...[
          Text('Vui lòng thử lại sau.', style: TextStyle(color: muted)),
          const SizedBox(height: AppSpace.sm),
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

/// Bank-app style QR sheet: close button, countdown, auto-closes when the
/// order expires or leaves Pending (paid / review).
class _PaymentQrPopup extends StatefulWidget {
  const _PaymentQrPopup({
    required this.order,
    required this.accountNumber,
    required this.qr,
  });

  /// How long the QR popup stays open before closing itself.
  static const lifetime = Duration(minutes: 5);

  final ValueListenable<PremiumPaymentOrder?> order;
  final String accountNumber;
  final Widget Function(PremiumPaymentOrder, double, String) qr;

  @override
  State<_PaymentQrPopup> createState() => _PaymentQrPopupState();
}

class _PaymentQrPopupState extends State<_PaymentQrPopup> {
  static const _ink = Color(0xff3b2a63);
  static const _purple = Color(0xff6a3fb5);
  Timer? _tick;
  final _openedAt = DateTime.now();
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.order.addListener(_check);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      _check();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.order.removeListener(_check);
    super.dispose();
  }

  Duration _remaining() {
    final left = _PaymentQrPopup.lifetime -
        DateTime.now().difference(_openedAt);
    return left.isNegative ? Duration.zero : left;
  }

  void _check() {
    final order = widget.order.value;
    if (order == null ||
        order.status != 'Pending' ||
        _remaining() == Duration.zero) {
      _close();
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order.value;
    final left = _remaining();
    final seconds = (left.inMilliseconds / 1000).ceil();
    final clock =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
    final fraction = (left.inMilliseconds /
            _PaymentQrPopup.lifetime.inMilliseconds)
        .clamp(0.0, 1.0);

    return Theme(
      data: AppTheme.light,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xffe9def7), Color(0xfffbf9ff)],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 8),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: const Text(
                              'Quét mã để thanh toán',
                              style: TextStyle(
                                color: _ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Đóng',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, color: _ink),
                        ),
                      ],
                    ),
                    Semantics(
                      liveRegion: seconds % 30 == 0,
                      label: 'Tự đóng sau $clock',
                      excludeSemantics: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.timer_outlined,
                                  size: 16,
                                  color: _purple,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Tự đóng sau $clock',
                                  style: const TextStyle(
                                    color: _purple,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: fraction,
                                minHeight: 4,
                                color: _purple,
                                backgroundColor: _purple.withValues(
                                  alpha: .15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _card(order),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(PremiumPaymentOrder? order) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1f3b2a63),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: const Color(0xfff3edfb),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xff7b4fc9), Color(0xff4a2a8a)],
                  ),
                ),
                child: const Icon(
                  Icons.account_balance_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.accountNumber,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: .8,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TPBank',
                    style: TextStyle(
                      color: _purple,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'VietQR',
                    style: TextStyle(
                      color: Color(0xffd8232a),
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = math.min(260.0, constraints.maxWidth);
                  return Center(
                    child: order == null
                        ? SizedBox.square(dimension: size)
                        : widget.qr(
                            order,
                            size,
                            'Mã QR chuyển khoản tới tài khoản ${widget.accountNumber}',
                          ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

