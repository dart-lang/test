import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('isContainedBy', () {
    // This check succeeds.
    check(2).isContainedBy([1, 2, 3]);

    // This check fails.
    check(4).isContainedBy([1, 2, 3]);
    // Expected: a value contained by [1, 2, 3]
    // Actual: <4>
    // Which: is not contained by [1, 2, 3]
  });
}
