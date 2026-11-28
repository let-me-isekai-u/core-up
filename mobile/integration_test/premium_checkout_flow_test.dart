import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/entitlement_provider.dart';
import 'package:core_up_mobile/providers/premium_provider.dart';
import 'package:core_up_mobile/providers/readiness_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _CheckoutTestStorage extends LocalStorageService {
  @override
  Future<void> saveSessionMode(String value) async {}

  @override
  Future<void> clearSessionMode() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Free opens Premium checkout and sees a QR from the sandbox API',
    (tester) async {
      final endpoint = Uri.parse(const String.fromEnvironment('API_BASE_URL'));
      expect(endpoint.host, anyOf('localhost', '127.0.0.1', '::1'));
      final suffix = DateTime.now().millisecondsSinceEpoch;
      final auth = AuthProvider(
        _CheckoutTestStorage(),
        tokenStorageKey: 'payment_qr_test_$suffix',
      );
      final entitlement = EntitlementProvider(auth);
      final readiness = ReadinessProvider(auth);
      final premium = PremiumProvider(auth);
      try {
        final session = await auth.auth(
          'register',
          'qr_test_$suffix',
          'NativeTest-123!',
          email: 'qr_test_$suffix@example.invalid',
        );
        expect(session, isNotNull, reason: auth.error);
        expect(auth.isAuthenticated, isTrue);
        entitlement.syncAccount();
        await entitlement.refresh();
        expect(entitlement.isKnown, isTrue);
        expect(entitlement.hasPremium, isFalse);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: auth),
              ChangeNotifierProvider.value(value: entitlement),
              ChangeNotifierProvider.value(value: readiness),
              ChangeNotifierProvider.value(value: premium),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: SafeArea(
                  child: SingleChildScrollView(child: PremiumLockedView()),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('NÂNG CẤP PREMIUM'));
        await tester.pumpAndSettle();
        final qr = find.byType(QrImageView);
        expect(qr, findsOneWidget);
        expect(find.text('Đang chờ thanh toán'), findsOneWidget);
        expect(find.textContaining('Thời gian còn lại'), findsOneWidget);
        expect(find.text('Quét mã để thanh toán'), findsOneWidget);
        expect(find.textContaining('Tự đóng sau'), findsOneWidget);
        expect(find.textContaining('mô phỏng'), findsNothing);
        expect(find.textContaining('kiểm thử'), findsNothing);
        expect(
          find.descendant(of: qr, matching: find.byType(CustomPaint)),
          findsOneWidget,
        );
        final view = Offset.zero & tester.getSize(find.byType(Scaffold).last);
        expect(view.contains(tester.getRect(qr).bottomRight), isTrue);
        expect(tester.takeException(), isNull);
        expect(entitlement.hasPremium, isFalse);

        if (const bool.fromEnvironment('CAPTURE_CHECKOUT_SCREEN')) {
          debugPrint('CHECKOUT_QR_READY_FOR_CAPTURE');
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(seconds: 5)),
          );
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await auth.continueAsGuest();
        premium.dispose();
        readiness.dispose();
        entitlement.dispose();
        auth.dispose();
      }
    },
    skip: !const bool.fromEnvironment('PAYMENT_QR_TEST_API'),
  );
}
