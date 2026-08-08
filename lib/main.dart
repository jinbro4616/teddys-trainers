import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/env/app_config.dart';
import 'core/notifications/fcm_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConfig.useFirebase) {
    // No `firebase_options.dart` yet — the native config files that
    // `flutterfire configure` drops in are enough for Android and iOS. Switch
    // to `DefaultFirebaseOptions.currentPlatform` once that file exists and web
    // is in scope.
    await Firebase.initializeApp();
    await registerBackgroundMessageHandler();
  }

  runApp(const ProviderScope(child: TeddysTrainersApp()));
}
