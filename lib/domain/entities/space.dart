enum SpaceStatus { pending, active, ended }

/// An isolated room for exactly one couple. Stored at `spaces/{spaceId}`.
class Space {
  const Space({
    required this.id,
    required this.memberIds,
    required this.createdBy,
    required this.status,
    this.inviteCode,
    this.inviteExpiresAt,
    this.pairedAt,
  });

  final String id;
  final List<String> memberIds;
  final String createdBy;
  final SpaceStatus status;

  /// Present only while [status] is [SpaceStatus.pending].
  final String? inviteCode;
  final DateTime? inviteExpiresAt;
  final DateTime? pairedAt;

  bool get isActive => status == SpaceStatus.active;

  String? partnerOf(String uid) {
    for (final id in memberIds) {
      if (id != uid) return id;
    }
    return null;
  }
}
