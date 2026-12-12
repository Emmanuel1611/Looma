/// "Paused sharing": one per member at `spaces/{id}/pauses/{uid}`.
///
/// While it is in effect the member's tracker writes no location, history
/// or place alerts, and the partner sees that sharing is paused and until
/// when. Deleting the doc resumes sharing.
class SharingPause {
  const SharingPause({required this.uid, this.pausedAt, this.until});

  final String uid;
  final DateTime? pausedAt;

  /// When sharing comes back on its own; null means "until I resume".
  final DateTime? until;

  bool isActiveAt(DateTime now) => until == null || now.isBefore(until!);
}
