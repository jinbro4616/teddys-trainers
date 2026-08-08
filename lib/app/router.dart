import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/domain/app_user.dart';
import '../features/auth/presentation/auth_providers.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/gym/presentation/gym_detail_screen.dart';
import '../features/gym/presentation/gym_picker_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/reservation/presentation/reservation_screen.dart';
import 'routes.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // go_router needs a Listenable to re-evaluate redirects; this bridges the
  // auth stream onto one.
  final authNotifier = ValueNotifier<AsyncValue<AppUser?>>(const AsyncLoading());
  ref.listen<AsyncValue<AppUser?>>(
    authStateProvider,
    (_, next) => authNotifier.value = next,
    fireImmediately: true,
  );
  ref.onDispose(authNotifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.splashPath,
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final auth = authNotifier.value;
      final location = state.matchedLocation;

      // Still resolving the very first auth check.
      if (auth.isLoading && !auth.hasValue) {
        return location == AppRoutes.splashPath ? null : AppRoutes.splashPath;
      }

      final user = auth.value;
      if (user == null) {
        return location == AppRoutes.loginPath ? null : AppRoutes.loginPath;
      }

      if (location == AppRoutes.loginPath ||
          location == AppRoutes.splashPath) {
        return AppRoutes.homePath;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splashPath,
        name: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.loginPath,
        name: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.homePath,
        name: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
        routes: [
          GoRoute(
            path: AppRoutes.gymPickerRelative,
            name: AppRoutes.gymPicker,
            builder: (context, state) => const GymPickerScreen(),
          ),
          GoRoute(
            path: AppRoutes.gymDetailRelative,
            name: AppRoutes.gymDetail,
            builder: (context, state) => GymDetailScreen(
              gymId: state.pathParameters['gymId']!,
            ),
            routes: [
              GoRoute(
                path: AppRoutes.reserveRelative,
                name: AppRoutes.reserve,
                builder: (context, state) => ReservationScreen(
                  gymId: state.pathParameters['gymId']!,
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
