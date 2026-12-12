import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'domain/entities/space.dart';
import 'presentation/auth/sign_in_screen.dart';
import 'presentation/home/home_screen.dart';
import 'presentation/pairing/pairing_screen.dart';
import 'presentation/providers.dart';
import 'presentation/widgets/async_view.dart';

class LoomaApp extends StatelessWidget {
  const LoomaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFE85D75));
    return MaterialApp(
      title: 'Looma',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE85D75),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const _Gate(),
    );
  }
}

/// Routes by state: signed out -> sign in; unpaired/pending -> pairing;
/// paired -> home.
class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authUidProvider);
    return AsyncView(
      value: uid,
      data: (uid) {
        if (uid == null) return const SignInScreen();
        final user = ref.watch(currentUserProvider);
        return AsyncView(
          value: user,
          data: (user) {
            if (user == null) return const LoadingScaffold();
            if (user.spaceId == null) return const PairingScreen();
            final space = ref.watch(spaceProvider);
            return AsyncView(
              value: space,
              data: (space) => switch (space?.status) {
                SpaceStatus.active => const HomeScreen(),
                _ => const PairingScreen(),
              },
            );
          },
        );
      },
    );
  }
}
