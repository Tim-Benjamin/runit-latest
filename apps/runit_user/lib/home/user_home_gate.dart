import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'user_home_screen.dart';

/// Decides what a signed-in customer sees: campus picker first, then home.
class UserHomeGate extends ConsumerWidget {
  const UserHomeGate({
    super.key,
    required this.onOpenSettings,
    required this.onNewOrder,
    required this.onOpenOrder,
    required this.onOpenOrders,
  });

  final VoidCallback onOpenSettings;
  final ValueChanged<OrderCategory> onNewOrder;
  final ValueChanged<RunitOrder> onOpenOrder;
  final VoidCallback onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);

    Future<void> signOut() => ref.read(authRepositoryProvider).signOut();

    final (key, child) = profile.when<(String, Widget)>(
      loading: () => ('loading', const RunitLoadingView()),
      error: (e, _) => (
        'error',
        RunitErrorView(error: e, onRetry: () => ref.invalidate(myProfileProvider)),
      ),
      data: (p) {
        if (p == null) {
          return (
            'missing',
            RunitErrorView(
              error: StateError('We couldn’t find your profile. Try again in a moment.'),
              onRetry: () => ref.invalidate(myProfileProvider),
            ),
          );
        }
        if (p.campusId == null) {
          return (
            'campus',
            CampusPickerScreen(
              onSignOut: signOut,
              onPicked: (campus) async {
                try {
                  await ref.read(runitRepositoryProvider).setHomeCampus(p.id, campus.id);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(friendlyError(e))));
                  }
                  rethrow;
                }
                // Let the check mark play, then reveal home.
                Future<void>.delayed(const Duration(milliseconds: 1000), () {
                  ref.invalidate(myProfileProvider);
                });
              },
            ),
          );
        }
        return (
          'home',
          UserHomeScreen(
            profile: p,
            onOpenSettings: onOpenSettings,
            onSignOut: signOut,
            onNewOrder: onNewOrder,
            onOpenOrder: onOpenOrder,
            onOpenOrders: onOpenOrders,
          ),
        );
      },
    );

    return RunitSwitcher(stateKey: key, child: child);
  }
}
