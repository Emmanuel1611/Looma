import 'dart:math';

/// 6-digit numeric invite codes.
///
/// Codes come from [Random.secure] so they can't be predicted from earlier
/// codes. 10^6 combinations is small, which is why codes also expire after
/// [inviteTtl], are single-use, and can only be fetched by exact id (the
/// rules deny listing `inviteCodes`).
abstract final class InviteCode {
  static const length = 6;
  static const inviteTtl = Duration(hours: 24);
  static final _pattern = RegExp(r'^[0-9]{6}$');

  static String generate([Random? random]) {
    final rng = random ?? Random.secure();
    // 100000..999999 avoids leading zeros that users tend to drop.
    return (100000 + rng.nextInt(900000)).toString();
  }

  static bool isValid(String code) => _pattern.hasMatch(code);

  /// Strips spaces/dashes users type when copying a code from a message.
  static String normalize(String input) => input.replaceAll(RegExp(r'[\s-]'), '');
}
