import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Account tab for customers: the shared account screen plus saved places.
class UserAccountScreen extends ConsumerWidget {
  const UserAccountScreen({
    super.key,
    required this.onOpenAnimations,
    required this.onSwitchCampus,
  });

  final VoidCallback onOpenAnimations;
  final VoidCallback onSwitchCampus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedPlacesProvider);
    final scheme = Theme.of(context).colorScheme;
    final places = saved.value ?? const <SavedPlace>[];

    return AccountScreen(
      onOpenAnimations: onOpenAnimations,
      onSwitchCampus: onSwitchCampus,
      onSignOut: () async {
        await RunitPush.unregister();
        await ref.read(authRepositoryProvider).signOut();
      },
      extraSections: [
        AccountSection(
          title: 'Saved places',
          children: [
            if (places.isEmpty)
              AccountTile(
                icon: Icons.star_border_rounded,
                title: saved.isLoading ? 'Loading…' : 'No saved places yet',
                value: 'Tap ☆ on the map when you pin a spot to save it here.',
              ),
            for (final place in places)
              Dismissible(
                key: ValueKey(place.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: RunitColors.coral,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: Space.xl),
                  child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                ),
                confirmDismiss: (_) async {
                  HapticFeedback.mediumImpact().ignore();
                  try {
                    await ref.read(placesRepositoryProvider).deleteSavedPlace(place.id);
                    return true;
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
                    }
                    return false;
                  }
                },
                onDismissed: (_) => ref.invalidate(savedPlacesProvider),
                child: AccountTile(
                  icon: SavedPlace.iconFor(place.icon),
                  title: place.label,
                  value: [place.name, place.note].where((s) => (s ?? '').isNotEmpty).join(' · '),
                  trailing: Icon(Icons.swipe_left_rounded, size: 18, color: scheme.outline),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
