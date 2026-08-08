import 'package:flutter/material.dart';

class SocialLoginButton extends StatelessWidget {
  const SocialLoginButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.background,
    this.foreground,
    this.enabled = true,
    this.trailingNote,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? background;
  final Color? foreground;

  /// A disabled-looking button that still calls [onPressed]. Kakao uses this so
  /// tapping it can explain that it is not supported yet, rather than being
  /// inert and leaving the user guessing.
  final bool enabled;

  final String? trailingNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = enabled
        ? (foreground ?? theme.colorScheme.onSurface)
        : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6);
    final bg = enabled
        ? (background ?? theme.colorScheme.surfaceContainerHighest)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4);

    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(icon, size: 20, color: fg),
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: 20,
                  child: trailingNote == null
                      ? null
                      : Icon(Icons.info_outline, size: 16, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
