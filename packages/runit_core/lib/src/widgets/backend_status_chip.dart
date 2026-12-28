import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_kind.dart';
import '../config/env.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';

/// Debug-only pill showing whether Supabase is wired up. Renders nothing in
/// release builds, so it's safe to leave on screens.
class BackendStatusChip extends ConsumerWidget {
  const BackendStatusChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kDebugMode) return const SizedBox.shrink();

    final ready = ref.watch(supabaseReadyProvider);
    final (color, label) = switch ((Env.hasSupabase, ready)) {
      (_, true) => (RunitColors.mint, 'Supabase connected'),
      (false, _) => (RunitColors.amber, 'Supabase not configured — see README'),
      (true, false) => (RunitColors.coral, 'Supabase failed to start — check env.json'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: Corners.pill,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            'DEV · $label',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
          ),
        ],
      ),
    );
  }
}
