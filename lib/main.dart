import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'presentation/providers.dart';
import 'services/background_location_service.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Channels must exist before the foreground service posts its notification.
  final notifications = NotificationService();
  await notifications.initialize();

  final background = BackgroundLocationService();
  await background.configure();

  runApp(
    ProviderScope(
      overrides: [
        notificationServiceProvider.overrideWithValue(notifications),
        backgroundServiceProvider.overrideWithValue(background),
      ],
      child: const LoomaApp(),
    ),
  );
}
