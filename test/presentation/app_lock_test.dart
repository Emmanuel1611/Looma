import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:looma/presentation/lock/app_lock.dart';
import 'package:looma/presentation/providers.dart';
import 'package:looma/services/app_lock_service.dart';
import 'package:material_ui/material_ui.dart';

class FakeLock extends AppLockService {
  FakeLock({required this.enabled, this.pass = true});
  bool enabled;
  bool pass;
  int prompts = 0;

  @override
  Future<bool> isEnabled() async => enabled;
  @override
  Future<void> setEnabled(bool value) async => enabled = value;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> authenticate({String reason = ''}) async {
    prompts++;
    return pass;
  }
}

Widget app(FakeLock lock, {String? uid = 'me'}) => ProviderScope(
  overrides: [
    appLockServiceProvider.overrideWithValue(lock),
    authUidProvider.overrideWith((_) => Stream.value(uid)),
  ],
  child: const MaterialApp(home: AppLockGate(child: Text('HOME'))),
);

void main() {
  testWidgets('disabled lock shows the app directly', (t) async {
    final lock = FakeLock(enabled: false);
    await t.pumpWidget(app(lock));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(lock.prompts, 0);
  });

  testWidgets('enabled lock prompts on launch and opens on success', (t) async {
    final lock = FakeLock(enabled: true);
    await t.pumpWidget(app(lock));
    await t.pumpAndSettle();
    expect(lock.prompts, 1);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('failed biometric keeps the app locked', (t) async {
    final lock = FakeLock(enabled: true, pass: false);
    await t.pumpWidget(app(lock));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsNothing);
    expect(find.text('Looma is locked'), findsOneWidget);
    lock.pass = true;
    await t.tap(find.text('Unlock'));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('signed-out users are never locked out of sign-in', (t) async {
    final lock = FakeLock(enabled: true);
    await t.pumpWidget(app(lock, uid: null));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(lock.prompts, 0);
  });
}
