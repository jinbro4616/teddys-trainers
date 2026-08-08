import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/env/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/ui/app_snack_bar.dart';
import 'auth_providers.dart';
import 'widgets/social_login_button.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  static const kakaoButtonKey = Key('login-kakao');
  static const googleButtonKey = Key('login-google');
  static const appleButtonKey = Key('login-apple');

  bool get _showApple => kIsWeb || Platform.isIOS || Platform.isMacOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(authControllerProvider);

    // Sign-in failures land here rather than on the button's call site.
    ref.listen(authControllerProvider, (previous, next) {
      final error = next.error;
      if (error != null) showAppError(context, error);
    });

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Icon(Icons.fitness_center,
                  size: 72, color: theme.colorScheme.primary),
              const SizedBox(height: 20),
              Text('테디스 트레이너스', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                '수업 예약을 시작하려면 로그인해 주세요',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Spacer(flex: 3),
              if (state.isLoading)
                const Padding(
                  padding: EdgeInsets.only(bottom: 24),
                  child: CircularProgressIndicator(),
                )
              else ...[
                SocialLoginButton(
                  key: kakaoButtonKey,
                  label: '카카오로 시작하기',
                  icon: Icons.chat_bubble,
                  enabled: false,
                  trailingNote: '준비 중',
                  // Deliberately reachable: tapping explains why it does
                  // nothing instead of silently ignoring the press.
                  onPressed: () => showAppError(
                    context,
                    const ProviderNotSupportedException('카카오'),
                  ),
                ),
                const SizedBox(height: 12),
                SocialLoginButton(
                  key: googleButtonKey,
                  label: 'Google로 시작하기',
                  icon: Icons.g_mobiledata,
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signInWithGoogle(),
                ),
                if (_showApple) ...[
                  const SizedBox(height: 12),
                  SocialLoginButton(
                    key: appleButtonKey,
                    label: 'Apple로 시작하기',
                    icon: Icons.apple,
                    background: Colors.black,
                    foreground: Colors.white,
                    onPressed: () =>
                        ref.read(authControllerProvider.notifier).signInWithApple(),
                  ),
                ],
              ],
              const SizedBox(height: 24),
              if (!AppConfig.useFirebase)
                Text(
                  'Firebase 미설정 상태입니다. 로컬 데모 계정으로 로그인됩니다.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
