import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('inAnyOrder', () async {
    // This check succeeds.
    await check(Stream.fromIterable(['second', 'first'])).withQueue.inAnyOrder([
      .it()..emits(.it()..equals('first')),
      .it()..emits(.it()..equals('second')),
    ]);

    // This check fails because no ordering satisfies both conditions.
    await check(Stream.fromIterable(['first', 'second'])).withQueue.inAnyOrder([
      .it()..emits(.it()..equals('first')),
      .it()..emits(.it()..equals('third')),
    ]);
    // Expected: a Stream<String> that:
    //   satisfies in any order:
    //     emits 'first'
    //     emits 'third'
    // Actual: a stream
    // Which: did not satisfy all conditions in any order
    // after satisfying 1 condition, failed to satisfy the condition at index 1 because it:
    //   Actual: emits 'second'
    //   Which: differs at offset 0:
    //     third
    //     second
    //     ^
  });
}
