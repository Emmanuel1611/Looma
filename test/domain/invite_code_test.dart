import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/logic/invite_code.dart';

void main() {
  test('generates 6-digit codes without a leading zero', () {
    final rng = Random(1);
    for (var i = 0; i < 2000; i++) {
      final code = InviteCode.generate(rng);
      expect(InviteCode.isValid(code), isTrue, reason: code);
      expect(code[0], isNot('0'));
    }
  });

  test('validates and normalizes user input', () {
    expect(InviteCode.normalize(' 123-456 '), '123456');
    expect(InviteCode.isValid('12345'), isFalse);
    expect(InviteCode.isValid('12345a'), isFalse);
    expect(InviteCode.isValid('1234567'), isFalse);
  });
}
