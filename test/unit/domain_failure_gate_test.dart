import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/network/domain_failure_gate.dart';

void main() {
  test('domain enters cooldown after repeated failures', () {
    DateTime current = DateTime(2026, 4, 22, 10, 0, 0);
    final DomainFailureGate gate = DomainFailureGate(
      cooldown: const Duration(minutes: 5),
      threshold: 3,
      now: () => current,
    );

    expect(gate.shouldSkip('example.com'), isFalse);
    gate.recordFailure('example.com');
    gate.recordFailure('example.com');
    expect(gate.shouldSkip('example.com'), isFalse);

    gate.recordFailure('example.com');
    expect(gate.shouldSkip('example.com'), isTrue);
  });

  test('success clears cooldown state for a domain', () {
    final DomainFailureGate gate = DomainFailureGate(threshold: 2);

    gate.recordFailure('example.com');
    gate.recordFailure('example.com');
    expect(gate.shouldSkip('example.com'), isTrue);

    gate.recordSuccess('example.com');
    expect(gate.shouldSkip('example.com'), isFalse);
  });

  test('cooldown expires after configured duration', () {
    DateTime current = DateTime(2026, 4, 22, 10, 0, 0);
    final DomainFailureGate gate = DomainFailureGate(
      cooldown: const Duration(minutes: 5),
      threshold: 2,
      now: () => current,
    );

    gate.recordFailure('example.com');
    gate.recordFailure('example.com');
    expect(gate.shouldSkip('example.com'), isTrue);

    current = current.add(const Duration(minutes: 6));
    expect(gate.shouldSkip('example.com'), isFalse);
  });
}
