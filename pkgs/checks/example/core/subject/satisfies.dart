import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('satisfies', () {
    // This check succeeds.
    check(3).satisfies((v) => v.isOdd, description: 'is odd');

    // This check fails.
    check(4).satisfies((v) => v.isOdd, description: 'is odd');
    // Expected: a int that:
    //   is odd
    // Actual: <4>
  });

  test('satisfies with which', () {
    // This check fails with extra detail from `which`.
    check(4).satisfies(
      (v) => v % 3 == 0,
      description: 'is divisible by 3',
      which: (v) => 'has remainder ${v % 3}',
    );
    // Expected: a int that:
    //   is divisible by 3
    // Actual: <4>
    // Which: has remainder 1
  });
}
