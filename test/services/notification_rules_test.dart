import 'package:flutter_test/flutter_test.dart';
import 'package:looma/domain/entities/check_in.dart';
import 'package:looma/services/notification_service.dart';

CheckIn c(CheckInType type, {String? placeId, String? message}) =>
    CheckIn(id: 'x', uid: 'b', type: type, placeId: placeId, placeName: 'Work', message: message);

void main() {
  test('muted places silence only their arrive/leave notifications', () {
    const muted = {'work'};
    expect(
      NotificationService.shouldNotify(c(CheckInType.arrival, placeId: 'work'), muted),
      isFalse,
    );
    expect(
      NotificationService.shouldNotify(c(CheckInType.departure, placeId: 'work'), muted),
      isFalse,
    );
    expect(
      NotificationService.shouldNotify(c(CheckInType.arrival, placeId: 'home'), muted),
      isTrue,
    );
    // Safety alerts and messages are never muted, even at a muted place.
    expect(NotificationService.shouldNotify(c(CheckInType.sos, placeId: 'work'), muted), isTrue);
    expect(NotificationService.shouldNotify(c(CheckInType.manual, placeId: 'work'), muted), isTrue);
  });

  test('quick messages read naturally', () {
    final (title, body) = NotificationService.describe(
      c(CheckInType.quickMessage, message: 'On my way'),
      partnerName: 'Amara',
    );
    expect(title, 'Amara: On my way');
    expect(body, 'Quick message');
  });
}
