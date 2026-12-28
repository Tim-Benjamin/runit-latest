import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_kind.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/pill_nav.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/runit_button.dart';
import '../widgets/runit_text_field.dart';
import 'auth_screen.dart' show AuthValidationFailed;

/// Account tab, shared by both apps: who you are, your campus, settings.
/// Each app adds its own sections through [extraSections].
class AccountScreen extends ConsumerWidget {
  const AccountScreen({
    super.key,
    required this.onOpenAnimations,
    required this.onSignOut,
    this.onSwitchCampus,
    this.extraSections = const [],
    this.roleLabel,
  });

  final VoidCallback onOpenAnimations;
  final Future<void> Function() onSignOut;

  /// Null hides the "switch campus" action (runners are tied to a campus).
  final VoidCallback? onSwitchCampus;
  final List<Widget> extraSections;
  final String? roleLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final profile = ref.watch(myProfileProvider).value;
    final campus = ref.watch(myCampusProvider).value;
    final kind = ref.watch(appKindProvider);
    final email = ref.watch(authSessionProvider).value?.user.email ??
        (ref.watch(supabaseReadyProvider) ? ref.read(authRepositoryProvider).session?.user.email : null);
    final step = MotionTokens.stagger;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, RunitNavScaffold.bottomSpace(context)),
          children: [
            FadeSlideIn(child: Text('Account', style: text.displaySmall)),
            const SizedBox(height: Space.xl),

            // ── Who you are ──
            FadeSlideIn(
              delay: step,
              child: Container(
                padding: const EdgeInsets.all(Space.xl),
                decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: RunitColors.mint,
                      foregroundImage: profile?.avatarUrl == null ? null : NetworkImage(profile!.avatarUrl!),
                      child: Text(
                        (profile?.firstName ?? '?').characters.first.toUpperCase(),
                        style: text.headlineSmall?.copyWith(color: RunitColors.cyprusInk),
                      ),
                    ),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(profile?.fullName ?? '…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleLarge?.copyWith(color: RunitColors.sand)),
                          if (email != null)
                            Text(email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7))),
                          const SizedBox(height: Space.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: RunitColors.sand.withValues(alpha: 0.14),
                              borderRadius: Corners.pill,
                            ),
                            child: Text(
                              roleLabel ?? (kind == AppKind.runner ? 'Runner' : 'Customer'),
                              style: text.labelSmall?.copyWith(color: RunitColors.mint, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.xl),

            FadeSlideIn(
              delay: step * 2,
              child: AccountSection(
                title: 'Profile',
                children: [
                  AccountTile(
                    icon: Icons.badge_outlined,
                    title: 'Name',
                    value: profile?.fullName,
                    onTap: profile == null ? null : () => _editProfile(context, profile),
                  ),
                  AccountTile(
                    icon: Icons.call_outlined,
                    title: 'Phone',
                    value: (profile?.phone ?? '').isEmpty ? 'Add so your runner can call you' : profile!.phone,
                    warn: (profile?.phone ?? '').isEmpty,
                    onTap: profile == null ? null : () => _editProfile(context, profile),
                  ),
                  AccountTile(
                    icon: Icons.school_outlined,
                    title: 'Campus',
                    value: campus == null ? 'Not set' : '${campus.name} · ${campus.code}',
                    onTap: onSwitchCampus,
                    trailing: onSwitchCampus == null ? const SizedBox.shrink() : null,
                  ),
                ],
              ),
            ),

            for (final (i, section) in extraSections.indexed)
              FadeSlideIn(delay: step * (3 + i), child: section),

            FadeSlideIn(
              delay: step * (3 + extraSections.length),
              child: AccountSection(
                title: 'Preferences',
                children: [
                  AccountTile(
                    icon: Icons.animation_rounded,
                    title: 'Animations',
                    value: switch (Motion.of(context).level) {
                      MotionLevel.full => 'Full',
                      MotionLevel.reduced => 'Reduced',
                      MotionLevel.off => 'Off',
                    },
                    onTap: onOpenAnimations,
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.md),
            RunitButton(
              label: 'Sign out',
              icon: const Icon(Icons.logout_rounded),
              variant: RunitButtonVariant.ghost,
              burst: false,
              onPressed: onSignOut,
            ),
            const SizedBox(height: Space.lg),
            Center(
              child: Text('${kind.displayName} · v0.5',
                  style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editProfile(BuildContext context, Profile profile) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _EditProfileSheet(profile: profile),
      );
}

/// A titled group of [AccountTile]s on one card.
class AccountSection extends StatelessWidget {
  const AccountSection({super.key, required this.title, required this.children, this.action});

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: Space.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(title.toUpperCase(),
                      style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 1.2)),
                ),
                ?action,
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: Corners.card,
              border: Border.all(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: scheme.outlineVariant),
                  c,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AccountTile extends StatelessWidget {
  const AccountTile({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
    this.trailing,
    this.warn = false,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return PressableScale(
      pressedScale: 0.985,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: warn ? RunitColors.amber : scheme.primary),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    if (value != null)
                      Text(value!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: warn ? RunitColors.amber : scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              trailing ?? (onTap == null ? const SizedBox.shrink() : Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditProfileSheet extends ConsumerStatefulWidget {
  const _EditProfileSheet({required this.profile});

  final Profile profile;

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.fullName);
  late final _phone = TextEditingController(text: widget.profile.phone ?? '');

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) throw const AuthValidationFailed();
    try {
      await ref.read(runitRepositoryProvider).updateProfile(
            widget.profile.id,
            fullName: _name.text,
            phone: _phone.text,
          );
      ref.invalidate(myProfileProvider);
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your details', style: text.headlineSmall),
            const SizedBox(height: Space.lg),
            RunitTextField(
              controller: _name,
              label: 'Full name',
              icon: Icons.badge_outlined,
              textCapitalization: TextCapitalization.words,
              validator: (v) => v.length < 2 ? 'Enter your name' : null,
            ),
            const SizedBox(height: Space.sm),
            RunitTextField(
              controller: _phone,
              label: 'Phone',
              icon: Icons.call_outlined,
              keyboardType: TextInputType.phone,
              helperText: 'Shared only with the runner or customer on your order.',
              validator: (v) {
                final digits = v.replaceAll(RegExp(r'\D'), '');
                if (digits.isEmpty) return null;
                return RegExp(r'^(0\d{9}|233\d{9})$').hasMatch(digits) ? null : 'Use a number like 024 123 4567';
              },
            ),
            const SizedBox(height: Space.xl),
            RunitButton(label: 'Save', onPressed: _save),
          ],
        ),
      ),
    );
  }
}
