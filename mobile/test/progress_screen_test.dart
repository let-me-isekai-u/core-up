import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _ProgressFixture extends WorkoutProvider {
  _ProgressFixture(super.auth);

  var requests = 0;

  @override
  Future<bool> loadProgress() async {
    requests++;
    if (requests == 1) return false;
    progress = {'totalWorkouts': 3};
    return true;
  }
}

void main() {
  testWidgets('progress error offers retry and suppresses empty totals', (
    tester,
  ) async {
    final auth = AuthProvider(LocalStorageService())
      ..status = AuthStatus.authenticated;
    final workout = _ProgressFixture(auth);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider<WorkoutProvider>.value(value: workout),
        ],
        child: const MaterialApp(home: Scaffold(body: ProgressScreen())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Không tải được tiến độ.'), findsOneWidget);
    expect(find.text('TỔNG BUỔI TẬP'), findsNothing);

    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(workout.requests, 2);
    expect(find.text('TỔNG BUỔI TẬP'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });
}
