import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ════════════════════════════════════════════════════════════════════════════
// Statuses (stories) and announcements, posted from the admin dashboard.
// ════════════════════════════════════════════════════════════════════════════

Color hexColor(String? hex, Color fallback) {
  final h = (hex ?? '').replaceFirst('#', '');
  if (h.length != 6) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

enum StoryKind {
  image,
  video,
  text;

  static StoryKind parse(Object? v) => StoryKind.values.firstWhere((k) => k.name == v, orElse: () => StoryKind.text);
}

class Story {
  Story({
    required this.id,
    required this.group,
    required this.kind,
    required this.createdAt,
    required this.views,
    required this.likes,
    required this.seen,
    required this.liked,
    this.mediaUrl,
    this.thumbUrl,
    this.body,
    this.caption,
    this.bg = const Color(0xFF004741),
    this.fg = const Color(0xFFF0EDE4),
    this.font = 'display',
    this.ctaLabel,
    this.ctaUrl,
    this.seconds = 6,
  });

  factory Story.fromJson(Map<String, dynamic> j) => Story(
        id: j['id'] as String,
        group: j['group_title'] as String? ?? 'RunIt',
        kind: StoryKind.parse(j['kind']),
        mediaUrl: j['media_url'] as String?,
        thumbUrl: j['thumb_url'] as String?,
        body: j['body'] as String?,
        caption: j['caption'] as String?,
        bg: hexColor(j['bg_color'] as String?, const Color(0xFF004741)),
        fg: hexColor(j['text_color'] as String?, const Color(0xFFF0EDE4)),
        font: j['font'] as String? ?? 'display',
        ctaLabel: j['cta_label'] as String?,
        ctaUrl: j['cta_url'] as String?,
        seconds: (j['seconds'] as num?)?.toInt() ?? 6,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        views: (j['views'] as num?)?.toInt() ?? 0,
        likes: (j['likes'] as num?)?.toInt() ?? 0,
        seen: j['seen'] == true,
        liked: j['liked'] == true,
      );

  final String id;
  final String group;
  final StoryKind kind;
  final String? mediaUrl;
  final String? thumbUrl;
  final String? body;
  final String? caption;
  final Color bg;
  final Color fg;
  final String font;
  final String? ctaLabel;
  final String? ctaUrl;
  final int seconds;
  final DateTime createdAt;

  // Change as the viewer interacts.
  int views;
  int likes;
  bool seen;
  bool liked;
}

/// One ring on the Home screen: a group's slides, oldest first.
class StoryRing {
  StoryRing(this.title, this.stories);

  final String title;
  final List<Story> stories;

  bool get allSeen => stories.every((s) => s.seen);

  /// Start at the first unseen slide (like WhatsApp).
  int get startIndex {
    final i = stories.indexWhere((s) => !s.seen);
    return i < 0 ? 0 : i;
  }

  Story get cover => stories.last;
}

class StoriesRepository {
  StoriesRepository(this._db);

  final SupabaseClient _db;

  Future<List<StoryRing>> feed(String app) async {
    final rows = await _db.rpc<dynamic>('story_feed', params: {'p_app': app});
    final stories = (rows as List).cast<Map<String, dynamic>>().map(Story.fromJson).toList();
    final groups = <String, List<Story>>{};
    for (final s in stories) {
      groups.putIfAbsent(s.group, () => []).add(s);
    }
    final rings = groups.entries.map((e) => StoryRing(e.key, e.value)).toList()
      // Unseen rings first, then the newest.
      ..sort((a, b) {
        if (a.allSeen != b.allSeen) return a.allSeen ? 1 : -1;
        return b.cover.createdAt.compareTo(a.cover.createdAt);
      });
    return rings;
  }

  Future<int> view(String id) async => ((await _db.rpc<dynamic>('view_story', params: {'p_story_id': id})) as num).toInt();

  /// Returns (liked, likes shown).
  Future<(bool, int)> toggleLike(String id) async {
    final rows = await _db.rpc<dynamic>('toggle_story_like', params: {'p_story_id': id});
    final row = (rows as List).first as Map;
    return (row['liked'] == true, (row['likes'] as num).toInt());
  }
}

// ── Announcements ──────────────────────────────────────────────────────────
enum AnnouncementTone { info, promo, warning, success }

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.isPopup,
    required this.tone,
    required this.audience,
    this.body,
    this.imageUrl,
    this.ctaLabel,
    this.ctaUrl,
  });

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String?,
        imageUrl: j['image_url'] as String?,
        ctaLabel: j['cta_label'] as String?,
        ctaUrl: j['cta_url'] as String?,
        isPopup: j['style'] == 'popup',
        tone: AnnouncementTone.values.firstWhere((t) => t.name == j['tone'], orElse: () => AnnouncementTone.info),
        audience: j['audience'] as String? ?? 'all',
      );

  final String id;
  final String title;
  final String? body;
  final String? imageUrl;
  final String? ctaLabel;
  final String? ctaUrl;
  final bool isPopup;
  final AnnouncementTone tone;
  final String audience;

  bool isFor(String app) => audience == 'all' || (audience == 'users' && app == 'user') || (audience == 'runners' && app == 'runner');

  Color get color => switch (tone) {
        AnnouncementTone.info => const Color(0xFF004741),
        AnnouncementTone.promo => const Color(0xFF00A88C),
        AnnouncementTone.warning => const Color(0xFFD98B13),
        AnnouncementTone.success => const Color(0xFF2E9E6B),
      };

  IconData get icon => switch (tone) {
        AnnouncementTone.info => Icons.info_outline_rounded,
        AnnouncementTone.promo => Icons.celebration_rounded,
        AnnouncementTone.warning => Icons.warning_amber_rounded,
        AnnouncementTone.success => Icons.campaign_rounded,
      };
}

class AnnouncementsRepository {
  AnnouncementsRepository(this._db, this._prefs);

  final SupabaseClient _db;
  final SharedPreferences _prefs;
  static const _seenKey = 'runit.announcements_seen';
  static const _hiddenKey = 'runit.announcements_hidden';

  /// Live list (RLS returns only active ones for my campus).
  Stream<List<Announcement>> watch(String app) => _db
      .from('announcements')
      .stream(primaryKey: ['id'])
      .order('created_at')
      .map((rows) => rows.map(Announcement.fromJson).where((a) => a.isFor(app)).toList());

  Set<String> _set(String key) {
    try {
      return (jsonDecode(_prefs.getString(key) ?? '[]') as List).cast<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _add(String key, String id) async {
    final s = _set(key)..add(id);
    await _prefs.setString(key, jsonEncode(s.toList()));
  }

  /// Popups show once per phone.
  bool popupSeen(String id) => _set(_seenKey).contains(id);
  Future<void> markPopupSeen(String id) => _add(_seenKey, id);

  /// Banners the person swiped away.
  bool hidden(String id) => _set(_hiddenKey).contains(id);
  Future<void> hide(String id) => _add(_hiddenKey, id);
}
