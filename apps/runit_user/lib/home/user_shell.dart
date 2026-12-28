import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:runit_core/runit_core.dart';

import '../market/cart.dart';

/// Signed-in customer frame: picks a campus first, then shows the tabs
/// (Home · Shop · Orders · Account) under the floating pill.
class UserShell extends ConsumerWidget {
  const UserShell({super.key, required this.shell, required this.children});

  final StatefulNavigationShell shell;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);
    final activeCount =
        ref.watch(myOrdersProvider).value?.where((o) => o.status.isActive).length ?? 0;
    final cartCount = ref.watch(cartProvider.select((c) => c.count));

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
              onSignOut: () => ref.read(authRepositoryProvider).signOut(),
              onPicked: (campus) => pickHomeCampus(context, ref, p, campus),
            ),
          );
        }
        // Opened by tapping a notification while the app was closed.
        final pending = RunitPush.takePending();
        if (pending != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) context.push('/track/${pending.orderId}');
          });
        }
        return (
          'tabs',
          RunitNavScaffold(
            index: shell.currentIndex,
            onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
            items: [
              const PillNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
              PillNavItem(
                icon: Icons.storefront_outlined,
                activeIcon: Icons.storefront_rounded,
                label: 'Shop',
                badge: cartCount,
              ),
              PillNavItem(
                icon: Icons.receipt_long_outlined,
                activeIcon: Icons.receipt_long_rounded,
                label: 'Orders',
                badge: activeCount,
              ),
              const PillNavItem(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Account'),
            ],
            body: AnnouncementPopupHost(
              child: FadeThroughStack(index: shell.currentIndex, children: children),
            ),
          ),
        );
      },
    );

    return RunitSwitcher(stateKey: key, child: child);
  }
}

/// Saves the home campus, lets the picker's check mark play, then refreshes.
Future<void> pickHomeCampus(BuildContext context, WidgetRef ref, Profile p, Campus campus) async {
  try {
    await ref.read(runitRepositoryProvider).setHomeCampus(p.id, campus.id);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
    rethrow;
  }
  Future<void>.delayed(const Duration(milliseconds: 1000), () {
    ref.invalidate(myProfileProvider);
  });
}
