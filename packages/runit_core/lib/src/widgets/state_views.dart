import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../theme/runit_tokens.dart';
import 'live_dot.dart';
import 'runit_button.dart';

/// Full-screen "loading" with the live dot.
class RunitLoadingView extends StatelessWidget {
  const RunitLoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LiveDot(size: 14),
            if (message != null) ...[
              const SizedBox(height: Space.md),
              Text(message!, style: text.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-screen error with a retry button.
class RunitErrorView extends StatelessWidget {
  const RunitErrorView({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.wifi_tethering_error_rounded, size: 48, color: scheme.onSurfaceVariant),
              const SizedBox(height: Space.lg),
              Text('Hmm, that didn’t load', style: text.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: Space.sm),
              Text(
                friendlyError(error),
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.xl),
              RunitButton(label: 'Try again', onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}
