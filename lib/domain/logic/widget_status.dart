import '../../core/geo.dart';
import '../entities/location_sample.dart';
import '../entities/saved_place.dart';
import '../entities/sharing_pause.dart';

/// The three lines the home-screen widget shows.
class WidgetStatus {
  const WidgetStatus({required this.title, required this.line1, this.line2 = ''});

  final String title;
  final String line1;
  final String line2;

  Map<String, String> toMap() => {'title': title, 'line1': line1, 'line2': line2};

  @override
  bool operator ==(Object other) =>
      other is WidgetStatus && other.title == title && other.line1 == line1 && other.line2 == line2;

  @override
  int get hashCode => Object.hash(title, line1, line2);

  @override
  String toString() => 'WidgetStatus($title | $line1 | $line2)';
}

/// Turns the partner's latest location into widget text. Pure, so it can be
/// tested and run in the background isolate.
///
/// Times are absolute ("Seen 14:05") rather than "5 min ago", because the
/// widget only redraws when the partner's location changes.
class WidgetStatusBuilder {
  const WidgetStatusBuilder();

  /// Closer than this reads as "Near you" instead of a distance.
  static const nearMeters = 150.0;

  WidgetStatus build({
    required bool paired,
    String? partnerName,
    LiveLocation? partner,
    LiveLocation? me,
    List<SavedPlace> places = const [],
    SharingPause? partnerPause,
    required DateTime now,
  }) {
    if (!paired) {
      return const WidgetStatus(title: 'Looma', line1: 'Invite your partner to start sharing');
    }
    final name = (partnerName == null || partnerName.trim().isEmpty)
        ? 'Your partner'
        : partnerName.trim();

    if (partnerPause != null && partnerPause.isActiveAt(now)) {
      final until = partnerPause.until;
      return WidgetStatus(
        title: name,
        line1: 'Paused sharing',
        line2: until == null ? 'Until they turn it back on' : 'Until ${_time(until, now)}',
      );
    }
    if (partner == null) {
      return WidgetStatus(title: name, line1: 'No location yet');
    }

    return WidgetStatus(
      title: name,
      line1: _where(partner, me, places),
      line2: [
        if (partner.batteryLevel != null)
          '${partner.isCharging ? '⚡' : '🔋'} ${partner.batteryLevel}%',
        if (partner.updatedAt != null) 'Seen ${_time(partner.updatedAt!, now)}',
      ].join(' · '),
    );
  }

  String _where(LiveLocation partner, LiveLocation? me, List<SavedPlace> places) {
    // Smallest matching place wins, so "Office" beats "Downtown".
    SavedPlace? at;
    for (final p in places) {
      final d = distanceInMeters(partner.lat, partner.lng, p.lat, p.lng);
      if (d <= p.radiusMeters && (at == null || p.radiusMeters < at.radiusMeters)) at = p;
    }
    if (at != null) return 'At ${at.name}';
    if (me == null) return 'Location shared';
    final d = distanceInMeters(partner.lat, partner.lng, me.lat, me.lng);
    if (d < nearMeters) return 'Near you';
    if (d < 1000) return '${(d / 10).round() * 10} m from you';
    final km = d / 1000;
    return '${km < 10 ? km.toStringAsFixed(1) : km.round()} km from you';
  }

  /// "14:05" today, "Mon 14:05" within a week, otherwise "12 Dec".
  static String _time(DateTime t, DateTime now) {
    final local = t.toLocal();
    final hm =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final days = day.difference(today).inDays;
    if (days == 0) return hm;
    if (days.abs() < 7) return '${_weekdays[local.weekday - 1]} $hm';
    return '${local.day} ${_months[local.month - 1]}';
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
}
