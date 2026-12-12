/// FNV-1a 31-bit hash. Stable across isolates and app restarts, unlike
/// [String.hashCode]; used for notification ids so the UI isolate and the
/// background isolate replace (not duplicate) each other's notifications.
int stableHash(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}
