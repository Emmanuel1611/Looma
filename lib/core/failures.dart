/// Domain-level error surfaced to the UI with a human-readable message.
class LoomaFailure implements Exception {
  const LoomaFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}
