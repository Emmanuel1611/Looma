import 'dart:async';

import '../domain/entities/check_in.dart';
import '../domain/repositories/check_in_repository.dart';

/// Emits check-ins written by the partner after [since].
///
/// Anything created before [since] is treated as history, so reconnecting
/// doesn't replay old notifications.
class PartnerActivityWatcher {
  PartnerActivityWatcher(this._checkIns);

  final CheckInRepository _checkIns;

  Stream<CheckIn> watch({required String spaceId, required String myUid, DateTime? since}) {
    final seen = <String>{};
    final cutoff = since ?? DateTime.now();
    return _checkIns.watchCheckIns(spaceId, limit: 20).expand((items) {
      final fresh = <CheckIn>[];
      for (final c in items.reversed) {
        if (!seen.add(c.id)) continue;
        if (c.uid == myUid) continue;
        final created = c.createdAt;
        if (created != null && created.isBefore(cutoff)) continue;
        fresh.add(c);
      }
      return fresh;
    });
  }
}
