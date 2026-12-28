import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:runit_core/runit_core.dart';

import 'runner_application_screen.dart';
import 'runner_status_screen.dart';

/// Decides what a signed-in runner sees:
/// no application → apply · pending/rejected/suspended → status ·
/// active → the tabs (Jobs · Earnings · Account) under the floating pill.
class RunnerShell extends ConsumerStatefulWidget {
  const RunnerShell({super.key, required this.shell, required this.children});

  final StatefulNavigationShell shell;
  final List<Widget> children;

  @override
  ConsumerState<RunnerShell> createState() => _RunnerShellState();
}

/// Flips to true when an approval arrives while the app is open, so the Jobs
/// tab can throw confetti (it resets the flag afterwards).
class JustApproved extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final runnerJustApprovedProvider = NotifierProvider<JustApproved, bool>(JustApproved.new);

class _RunnerShellState extends ConsumerState<RunnerShell> {
  bool _reapplying = false;
  RunnerStatus? _lastStatus;

  Future<void> _signOut() => ref.read(authRepositoryProvider).signOut();

  void _refresh() => ref.invalidate(myRunnerProfileProvider);

  @override
  Widget build(BuildContext context) {
    final runner = ref.watch(myRunnerProfileProvider);
    final shell = widget.shell;

    final (key, child) = runner.when<(String, Widget)>(
      loading: () => ('loading', const RunitLoadingView()),
      error: (e, _) => ('error', RunitErrorView(error: e, onRetry: _refresh)),
      data: (r) {
        if (_lastStatus == RunnerStatus.pending && r?.status == RunnerStatus.active) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => ref.read(runnerJustApprovedProvider.notifier).set(true),
          );
        }
        _lastStatus = r?.status;

        if (r == null || _reapplying) {
          return (
            'apply',
            RunnerApplicationScreen(
              existing: r,
              onSignOut: _signOut,
              onSubmitted: () {
                setState(() => _reapplying = false);
                _refresh();
              },
            ),
          );
        }
        if (r.status == RunnerStatus.active) {
          // Opened by tapping a ring / notification while the app was closed.
          final pending = RunitPush.takePending();
          if (pending != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              context.push(pending.isRing ? '/ring/${pending.orderId}' : '/delivery/${pending.orderId}');
            });
          }
          return (
            'active',
            RunitNavScaffold(
              index: shell.currentIndex,
              onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
              items: const [
                PillNavItem(icon: Icons.bolt_outlined, activeIcon: Icons.bolt_rounded, label: 'Jobs'),
                PillNavItem(
                  icon: Icons.account_balance_wallet_outlined,
                  activeIcon: Icons.account_balance_wallet_rounded,
                  label: 'Earnings',
                ),
                PillNavItem(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Account'),
              ],
              body: AnnouncementPopupHost(
                child: FadeThroughStack(index: shell.currentIndex, children: widget.children),
              ),
            ),
          );
        }
        return (
          'status-${r.status.name}',
          RunnerStatusScreen(
            runner: r,
            onSignOut: _signOut,
            onReapply: () => setState(() => _reapplying = true),
          ),
        );
      },
    );

    return RunitSwitcher(stateKey: key, child: child);
  }
}
