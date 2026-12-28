import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'router.dart';

class RunitUserApp extends ConsumerWidget {
  const RunitUserApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'RunIt',
      debugShowCheckedModeBanner: false,
      theme: RunitTheme.light(),
      darkTheme: RunitTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(userRouterProvider),
      // Resolves the animation setting once for every screen below.
      builder: (context, child) => RunitMotionScope(
        child: RunitPushScope(
          // Any order notification opens that order's tracking page.
          onTap: (tap) {
            if (RunitPush.visibleOrderId == tap.orderId) return;
            ref.read(userRouterProvider).push(UserRoutes.order(tap.orderId));
          },
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
