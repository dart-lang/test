// Copyright (c) 2022, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../test_shared.dart';

void main() {
  group('TypeChecks', () {
    group('isA', () {
      test('happy case', () {
        check(1).isA<int>();
      });
      test('failure case', () {
        check(1).isRejectedBy(.it()..isA<String>(), which: ['is a int']);
      });
      test('evaluates condition', () {
        check(1).isRejectedBy(
          .it()..isA<int>(.it()..isGreaterThan(2)),
          which: ['is not greater than <2>'],
        );
      });
      test('returns valid subject', () {
        check(1).isA<int>().isGreaterThan(0);
      });
    });
    test('isNotA', () {
      check(1).isNotA<String>();

      check(1).isRejectedBy(.it()..isNotA<int>(), which: ['is a int']);
      check(1).isRejectedBy(.it()..isNotA<num>(), which: ['is a num']);
    });
  });
  group('HasField', () {
    group('has', () {
      test('happy case', () {
        check(1).has('isOdd', (v) => v.isOdd).isTrue;
      });
      test('failure case', () {
        check(null).isRejectedBy(
          .it()
            ..has('foo', (v) {
              Error.throwWithStackTrace(
                UnimplementedError(),
                StackTrace.fromString('fake trace'),
              );
            }).isNotNull(),
          which: [
            'threw while trying to read foo: <UnimplementedError> at:',
            '  fake trace',
          ],
        );
      });
      test('returns valid subject', () {
        check(1).has('isOdd', (v) => v.isOdd).isTrue;
      });
    });

    test('which', () {
      check(true).which(.it()..isTrue);
    });

    test('not', () {
      check(false).not(.it()..isTrue);
      check(true).isRejectedBy(
        .it()..not(.it()..isTrue),
        which: ['is a value that:', '    is true'],
      );
    });

    group('anyOf', () {
      test('succeeds for happy case', () {
        check(-10).anyOf([.it()..isGreaterThan(1), .it()..isLessThan(-1)]);
      });
      test('rejects values that do not satisfy any condition', () {
        check(0).isRejectedBy(
          .it()..anyOf([.it()..isGreaterThan(1), .it()..isLessThan(-1)]),
          which: ['did not match any condition'],
        );
      });
    });

    group('satisfies', () {
      test('succeeds when predicate returns true', () {
        var whichCalled = false;
        check(3).satisfies(
          (v) => v.isOdd,
          description: 'is odd',
          which: (_) {
            whichCalled = true;
            return 'was even';
          },
        );
        check(whichCalled).isFalse;
      });
      test('rejects with default description when predicate returns false', () {
        check(2).isRejectedBy(.it()..satisfies((v) => v.isOdd));
        check(
          Condition.it<int>()..satisfies((v) => v.isOdd),
        ).hasSyncDescription().deepEquals(['  satisfies a predicate']);
      });
      test('uses custom description when provided', () {
        check(
          Condition.it<int>()..satisfies((v) => v.isOdd, description: 'is odd'),
        ).hasSyncDescription().deepEquals(['  is odd']);
      });
      test('splits multiline description into lines', () {
        check(
          Condition.it<int>()
            ..satisfies((v) => v.isOdd, description: 'is odd\nand positive'),
        ).hasSyncDescription().deepEquals(['  is odd', '  and positive']);
      });
      test('uses which callback when provided', () {
        check(4).isRejectedBy(
          .it()..satisfies(
            (v) => v % 3 == 0,
            description: 'is divisible by 3',
            which: (v) => 'has remainder ${v % 3}',
          ),
          which: ['has remainder 1'],
        );
      });
      test('splits multiline which into lines', () {
        check(4).isRejectedBy(
          .it()
            ..satisfies((v) => v.isOdd, which: (v) => 'was $v\nwhich is even'),
          which: ['was 4', 'which is even'],
        );
      });
      test('omits which when callback returns null or empty string', () {
        check(
          2,
        ).isRejectedBy(.it()..satisfies((v) => v.isOdd, which: (_) => null));
        check(
          2,
        ).isRejectedBy(.it()..satisfies((v) => v.isOdd, which: (_) => ''));
      });
    });
  });

  group('BoolChecks', () {
    test('isTrue', () {
      check(true).isTrue;

      check(false).isRejectedBy(.it()..isTrue);
    });

    test('isFalse', () {
      check(false).isFalse;

      check(true).isRejectedBy(.it()..isFalse);
    });
  });

  group('EqualityChecks', () {
    test('equals', () {
      check(1).equals(1);

      check(1).isRejectedBy(.it()..equals(2), which: ['is not equal']);
    });
    test('identical', () {
      check(1).identicalTo(1);

      check(1).isRejectedBy(.it()..identicalTo(2), which: ['is not identical']);
    });
  });
  group('NullabilityChecks', () {
    group('isNotNull', () {
      test('happy case', () {
        check(1).isNotNull();
      });
      test('failure case', () {
        check(null).isRejectedBy(.it()..isNotNull());
      });
      test('evaluates condition', () {
        check(1).isRejectedBy(
          .it()..isNotNull(.it()..identicalTo(2)),
          which: ['is not identical'],
        );
      });
      test('returns valid subject', () {
        check(1).isNotNull().identicalTo(1);
      });
    });
    test('isNull', () {
      check(null).isNull;

      check(1).isRejectedBy(.it()..isNull);
    });
  });

  group('ComparableChecks on Duration', () {
    group('isGreaterThan', () {
      test('succeeds for greater', () {
        check(
          const Duration(seconds: 10),
        ).isGreaterThan(const Duration(seconds: 1));
      });
      test('fails for equal', () {
        check(const Duration(seconds: 10)).isRejectedBy(
          .it()..isGreaterThan(const Duration(seconds: 10)),
          which: ['is not greater than <0:00:10.000000>'],
        );
      });
      test('fails for less', () {
        check(const Duration(seconds: 10)).isRejectedBy(
          .it()..isGreaterThan(const Duration(seconds: 50)),
          which: ['is not greater than <0:00:50.000000>'],
        );
      });
    });
    group('isGreaterOrEqual', () {
      test('succeeds for greater', () {
        check(
          const Duration(seconds: 10),
        ).isGreaterOrEqual(const Duration(seconds: 1));
      });
      test('succeeds for equal', () {
        check(
          const Duration(seconds: 10),
        ).isGreaterOrEqual(const Duration(seconds: 10));
      });
      test('fails for less', () {
        check(const Duration(seconds: 10)).isRejectedBy(
          .it()..isGreaterOrEqual(const Duration(seconds: 50)),
          which: ['is not greater than or equal to <0:00:50.000000>'],
        );
      });
    });
    group('isLessThan', () {
      test('succeeds for less', () {
        check(
          const Duration(seconds: 1),
        ).isLessThan(const Duration(seconds: 10));
      });
      test('fails for equal', () {
        check(const Duration(seconds: 10)).isRejectedBy(
          .it()..isLessThan(const Duration(seconds: 10)),
          which: ['is not less than <0:00:10.000000>'],
        );
      });
      test('fails for greater', () {
        check(const Duration(seconds: 50)).isRejectedBy(
          .it()..isLessThan(const Duration(seconds: 10)),
          which: ['is not less than <0:00:10.000000>'],
        );
      });
    });
    group('isLessOrEqual', () {
      test('succeeds for less', () {
        check(
          const Duration(seconds: 10),
        ).isLessOrEqual(const Duration(seconds: 50));
      });
      test('succeeds for equal', () {
        check(
          const Duration(seconds: 10),
        ).isLessOrEqual(const Duration(seconds: 10));
      });
      test('fails for greater', () {
        check(const Duration(seconds: 10)).isRejectedBy(
          .it()..isLessOrEqual(const Duration(seconds: 1)),
          which: ['is not less than or equal to <0:00:01.000000>'],
        );
      });
    });
  });
}
