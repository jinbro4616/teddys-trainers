import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/notifications/notification_providers.dart';
import 'router.dart';
import 'theme.dart';

class TeddysTrainersApp extends ConsumerWidget {
  const TeddysTrainersApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the FCM token bound to whoever is signed in. No-op without Firebase.
    ref.watch(fcmRegistrationProvider);

    return MaterialApp.router(
      title: '테디스 트레이너스',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: ref.watch(routerProvider),
      // Korean copy throughout, including the Material date picker.
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
