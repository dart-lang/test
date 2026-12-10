import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('isSubstringOf', () {
    // This check succeeds.
    check('World').isSubstringOf('Hello, World!');

    // This check fails.
    check('Goodbye').isSubstringOf('Hello, World!');
    // Expected: a substring of 'Hello, World!'
    // Actual: 'Goodbye'
    // Which: is not a substring of 'Hello, World!'
  });
}
