import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/app_lock_service.dart';
import '../providers.dart';
import '../widgets/async_view.dart';

final appLockServiceProvider = Provider<AppLockService>((_) => AppLockService());

/// Whether the biometric lock is turned on (device-local setting).
class AppLockController extends AsyncNotifier<bool> {
  AppLockService get _service => ref.read(appLockServiceProvider);

  @override
  Future<bool> build() => _service.isEnabled();

  /// Turning the lock on asks for a biometric first, so nobody enables it
  /// on a phone whose sensor they can't pass.
  Future<String?> setEnabled(bool value) async {
    if (value) {
      if (!await _service.isAvailable()) {
        return 'Set up a fingerprint, face or screen lock on this phone first.';
      }
      if (!await _service.authenticate(reason: 'Confirm to turn on app lock')) {
        return null;
      }
    }
    await _service.setEnabled(value);
    state = AsyncData(value);
    return null;
  }
}

final appLockControllerProvider = AsyncNotifierProvider<AppLockController, bool>(
  AppLockController.new,
);

/// Covers the app with a lock screen on launch and after it has been in the
/// background for [relockAfter]. Location sharing keeps running underneath:
/// it lives in the background service, not in this UI.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({
    super.key,
    required this.child,
    this.relockAfter = const Duration(seconds: 30),
  });

  final Widget child;
  final Duration relockAfter;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  bool _locked = true;
  bool _prompting = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // The system biometric sheet itself pauses the app; ignore that.
        if (!_prompting) _backgroundedAt ??= DateTime.now();
      case AppLifecycleState.resumed:
        final since = _backgroundedAt;
        _backgroundedAt = null;
        if (since != null && DateTime.now().difference(since) >= widget.relockAfter) {
          setState(() => _locked = true);
        }
      default:
        break;
    }
  }

  Future<void> _unlock() async {
    if (_prompting) return;
    setState(() => _prompting = true);
    final ok = await ref.read(appLockServiceProvider).authenticate();
    if (!mounted) return;
    setState(() {
      _prompting = false;
      if (ok) _locked = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(appLockControllerProvider).value ?? false;
    final signedIn = ref.watch(authUidProvider).value != null;
    if (!enabled || !signedIn || !_locked) return widget.child;
    return _LockScreen(onUnlock: _unlock, busy: _prompting);
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.onUnlock, required this.busy});

  final Future<void> Function() onUnlock;
  final bool busy;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  @override
  void initState() {
    super.initState();
    // Prompt straight away; the button is there if they cancel.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onUnlock());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.asset('assets/branding/logo.png', width: 88, height: 88),
              ),
              const SizedBox(height: 16),
              Text('Looma is locked', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text('Use your fingerprint, face or screen lock to open.'),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: widget.busy ? null : widget.onUnlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Menu action used by the home screen.
Future<void> toggleAppLock(BuildContext context, WidgetRef ref) async {
  final enabled = ref.read(appLockControllerProvider).value ?? false;
  final error = await ref.read(appLockControllerProvider.notifier).setEnabled(!enabled);
  if (!context.mounted) return;
  if (error != null) {
    showError(context, error);
  } else {
    final now = ref.read(appLockControllerProvider).value ?? false;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(now ? 'App lock is on' : 'App lock is off')));
  }
}
