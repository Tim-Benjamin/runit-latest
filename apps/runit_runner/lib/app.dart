import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'router.dart';

class RunitRunnerApp extends ConsumerWidget {
  const RunitRunnerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'RunIt Runner',
      debugShowCheckedModeBanner: false,
      theme: RunitTheme.light(),
      darkTheme: RunitTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(runnerRouterProvider),
      // Resolves the animation setting once for every screen below.
      builder: (context, child) => RunitMotionScope(
        child: RunitPushScope(
          onTap: (tap) {
            final router = ref.read(runnerRouterProvider);
            if (tap.isRing) {
              // Already ringing for it on screen → nothing to do.
              if (RunitPush.ringingOrderId == tap.orderId) return;
              router.push(RunnerRoutes.ringFor(tap.orderId));
            } else if (tap.kind != 'cancelled') {
              router.push(RunnerRoutes.deliveryFor(tap.orderId));
            } else {
              router.go(RunnerRoutes.home);
            }
          },
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
