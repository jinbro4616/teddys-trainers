import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/env/app_config.dart';
import 'core/notifications/fcm_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConfig.useFirebase) {
    // Only Android is registered so far, so `currentPlatform` throws on the
    // other targets. Run `flutterfire configure` again to add one.
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await registerBackgroundMessageHandler();
  }

  runApp(const ProviderScope(child: TeddysTrainersApp()));
}
