import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/link_intake_service.dart';

/// Lien entrant `noklyr://pair?...` (intent Android) → valeur consommable.
void main() {
  test('getPendingLink livre un lien reçu avant le montage du shell', () async {
    final service = LinkIntakeService(
      invoker: (method, _) async =>
          method == 'getPendingLink' ? 'noklyr://pair?h=127.0.0.1&p=8765&t=a' : null,
    );
    expect(service.pendingLink.value, isNull);

    await service.attachChannelHandler();

    expect(service.pendingLink.value, 'noklyr://pair?h=127.0.0.1&p=8765&t=a');
    service.consume();
    expect(service.pendingLink.value, isNull);
  });

  test('un lien poussé par le natif notifie et reste consommable une fois', () async {
    final service = LinkIntakeService(invoker: (method, _) async => null);
    var notifications = 0;
    service.addListener(() => notifications++);

    service.inject('noklyr://pair?h=10.0.0.2&p=8765&t=b');
    expect(notifications, 1);
    expect(service.pendingLink.value, contains('10.0.0.2'));

    service.consume();
    service.consume();
    expect(service.pendingLink.value, isNull);
    expect(notifications, 1, reason: 'consume() ne renotifie pas');
  });

  test('un getPendingLink vide n’arme rien', () async {
    final service = LinkIntakeService(invoker: (method, _) async => '');
    await service.attachChannelHandler();
    expect(service.pendingLink.value, isNull);
  });
}
