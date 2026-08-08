import 'package:flutter/material.dart';

import '../error/app_exception.dart';

/// Floating SnackBars stand in for toasts here — it keeps the confirmation
/// consistent with the rest of Material and avoids a native dependency just to
/// show a line of text.
void showAppToast(BuildContext context, String message) {
  _show(context, message, icon: Icons.check_circle_outline);
}

/// Shows the Korean copy carried by [AppException]s; anything else falls back
/// to a generic message.
void showAppError(BuildContext context, Object error) {
  _show(
    context,
    messageOf(error),
    icon: Icons.error_outline,
    background: Theme.of(context).colorScheme.errorContainer,
    foreground: Theme.of(context).colorScheme.onErrorContainer,
  );
}

void _show(
  BuildContext context,
  String message, {
  required IconData icon,
  Color? background,
  Color? foreground,
}) {
  final theme = Theme.of(context);
  final fg = foreground ?? theme.colorScheme.onInverseSurface;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: background ?? theme.colorScheme.inverseSurface,
        duration: const Duration(seconds: 2),
        content: Row(
          children: [
            Icon(icon, size: 20, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: TextStyle(color: fg)),
            ),
          ],
        ),
      ),
    );
}
