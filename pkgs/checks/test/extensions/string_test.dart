// Copyright (c) 2022, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../test_shared.dart';

void main() {
  group('StringChecks', () {
    test('contains', () {
      check('bob').contains('bo');
      check('bob').isRejectedBy(
        .it()..contains('kayleb'),
        which: ["does not contain 'kayleb'"],
      );
    });
    test('isSubstringOf', () {
      check('bo').isSubstringOf('bob');
      check('kayleb').isRejectedBy(
        .it()..isSubstringOf('bob'),
        which: ["is not a substring of 'bob'"],
      );
    });
    test('length', () {
      check('bob').length.equals(3);
    });
    test('isEmpty', () {
      check('').isEmpty;
      check('bob').isRejectedBy(.it()..isEmpty, which: ['is not empty']);
    });
    test('isNotEmpty', () {
      check('bob').isNotEmpty;
      check('').isRejectedBy(.it()..isNotEmpty, which: ['is empty']);
    });
    group('startsWith', () {
      test('succeeds for happy case', () {
        check('bob').startsWith('bo');
        check('bob').startsWith(RegExp('b+'));
      });
      test('reports index of different character', () {
        check('bob').isRejectedBy(
          .it()..startsWith('kayleb'),
          which: ['differs at offset 0:', '  kayleb', '  bob', '  ^'],
        );
        check('hit and run away').isRejectedBy(
          .it()..startsWith('hat'),
          which: ['differs at offset 1:', '  hat', '  hit and run ...', '   ^'],
        );
      });
      test(
        'reports truncated index of different character in large string',
        () {
          check('blah blah blah hit blah blah blah').isRejectedBy(
            .it()..startsWith('blah blah blah hat'),
            which: [
              'differs at offset 16:',
              '  ... lah blah hat',
              '  ... lah blah hit blah bl ...',
              '                ^',
            ],
          );
        },
      );
      test('reports missing trailing characters', () {
        check('bob').isRejectedBy(
          .it()..startsWith('bobby'),
          which: ['is too short with missing trailing characters:', 'by'],
        );
      });
      test('reports an empty string', () {
        check('').isRejectedBy(
          .it()..startsWith('bob'),
          actual: ['an empty string'],
          which: ['is missing all expected characters:', 'bob'],
        );
      });
      test('reports a non-String pattern without offset', () {
        check('bob').isRejectedBy(
          .it()..startsWith(RegExp('o')),
          which: ['does not start with <RegExp: pattern=o flags=>'],
        );
      });
    });
    test('endsWith', () {
      check('bob').endsWith('ob');
      check('bob').isRejectedBy(
        .it()..endsWith('kayleb'),
        which: ["does not end with 'kayleb'"],
      );
    });

    group('matches', () {
      test('succeeds for strings that match a regex', () {
        check('123').matchesPattern(RegExp(r'\d\d\d'));
      });
      test('succeeds for strings that match a string pattern', () {
        check(r'\d').matchesPattern(r'\d');
      });
      test('fails for non-matching regex', () {
        check('abc').isRejectedBy(
          .it()..matchesPattern(RegExp(r'\d\d\d')),
          which: [r'does not match <RegExp: pattern=\d\d\d flags=>'],
        );
      });
      test('fails for non-matching string pattern', () {
        // A string is _not_ converted to a regex, string patterns must match
        // directly.
        check('123').isRejectedBy(
          .it()..matchesPattern(r'\d\d\d'),
          which: [r"does not match '\\d\\d\\d'"],
        );
      });
      test('can be described', () {
        check(Condition.it<String>()..matchesPattern(RegExp(r'\d\d\d')))
            .hasSyncDescription()
            .deepEquals([r'  matches <RegExp: pattern=\d\d\d flags=>']);
        check(
          Condition.it<String>()..matchesPattern('abc'),
        ).hasSyncDescription().deepEquals([r"  matches 'abc'"]);
      });
    });

    group('containsInOrder', () {
      test('happy case', () {
        check('foo bar baz').containsInOrder(['foo', 'baz']);
      });
      test('reports when first substring is missing', () {
        check('baz').isRejectedBy(
          .it()..containsInOrder(['foo', 'baz']),
          which: ['does not have a match for the substring \'foo\''],
        );
      });
      test('reports when substring is missing following a match', () {
        check('foo bar').isRejectedBy(
          .it()..containsInOrder(['foo', 'baz']),
          which: [
            'does not have a match for the substring \'baz\'',
            'following the other matches up to character 3',
          ],
        );
      });
    });

    group('equals', () {
      test('succeeeds for happy case', () {
        check('foo').equals('foo');
      });
      test('succeeeds for equal empty strings', () {
        check('').equals('');
      });
      test('reports extra characters for long string', () {
        check('foobar').isRejectedBy(
          .it()..equals('foo'),
          which: ['is too long with unexpected trailing characters:', 'bar'],
        );
      });
      test('reports extra characters for long string against empty', () {
        check(
          'foo',
        ).isRejectedBy(.it()..equals(''), which: ['is not the empty string']);
      });
      test('reports truncated extra characters for very long string', () {
        check('foobar baz more stuff').isRejectedBy(
          .it()..equals('foo'),
          which: [
            'is too long with unexpected trailing characters:',
            'bar baz mo ...',
          ],
        );
      });
      test('reports missing characters for short string', () {
        check('foo').isRejectedBy(
          .it()..equals('foobar'),
          which: ['is too short with missing trailing characters:', 'bar'],
        );
      });
      test('reports missing characters for empty string', () {
        check('').isRejectedBy(
          .it()..equals('foo bar baz'),
          actual: ['an empty string'],
          which: ['is missing all expected characters:', 'foo bar ba ...'],
        );
      });
      test('reports truncated missing characters for very short string', () {
        check('foo').isRejectedBy(
          .it()..equals('foobar baz more stuff'),
          which: [
            'is too short with missing trailing characters:',
            'bar baz mo ...',
          ],
        );
      });
      test('reports index of different character', () {
        check('hit').isRejectedBy(
          .it()..equals('hat'),
          which: ['differs at offset 1:', '  hat', '  hit', '   ^'],
        );
      });
      test(
        'reports truncated index of different character in large string',
        () {
          check('blah blah blah hit blah blah blah').isRejectedBy(
            .it()..equals('blah blah blah hat blah blah blah'),
            which: [
              'differs at offset 16:',
              '  ... lah blah hat blah bl ...',
              '  ... lah blah hit blah bl ...',
              '                ^',
            ],
          );
        },
      );
    });

    group('equalsIgnoringCase', () {
      test('succeeeds for happy case', () {
        check('FOO').equalsIgnoringCase('foo');
        check('foo').equalsIgnoringCase('FOO');
      });
      test('reports original extra characters for long string', () {
        check('FOOBAR').isRejectedBy(
          .it()..equalsIgnoringCase('foo'),
          which: ['is too long with unexpected trailing characters:', 'BAR'],
        );
      });
      test('reports original missing characters for short string', () {
        check('FOO').isRejectedBy(
          .it()..equalsIgnoringCase('fooBAR'),
          which: ['is too short with missing trailing characters:', 'BAR'],
        );
      });
      test('reports index of different character with original characters', () {
        check('HiT').isRejectedBy(
          .it()..equalsIgnoringCase('hAt'),
          which: ['differs at offset 1:', '  hAt', '  HiT', '   ^'],
        );
      });
    });

    group('equalsIgnoringWhitespace', () {
      test('allows differing internal whitespace', () {
        check('foo \t\n bar').equalsIgnoringWhitespace('foo bar');
      });
      test('allows extra leading/trailing whitespace', () {
        check(' foo ').equalsIgnoringWhitespace('foo');
      });
      test('allows missing leading/trailing whitespace', () {
        check('foo').equalsIgnoringWhitespace(' foo ');
      });
      test('reports collapsed extra characters for long string', () {
        check('foo \t bar \n baz').isRejectedBy(
          .it()..equalsIgnoringWhitespace('foo bar'),
          which: [
            "with whitespace collapsed to 'foo bar baz' it:",
            '  is too long with unexpected trailing characters:',
            '   baz',
          ],
        );
      });
      test('reports collapsed missing characters for short string', () {
        check('foo  bar').isRejectedBy(
          .it()..equalsIgnoringWhitespace('foo bar baz'),
          which: [
            "with whitespace collapsed to 'foo bar' it:",
            '  is too short with missing trailing characters:',
            '   baz',
          ],
        );
      });
      test('reports index of different character in collapsed string', () {
        check('x  hit  x').isRejectedBy(
          .it()..equalsIgnoringWhitespace('x hat x'),
          which: [
            "with whitespace collapsed to 'x hit x' it:",
            '  differs at offset 3:',
            '    x hat x',
            '    x hit x',
            '       ^',
          ],
        );
      });
    });
  });
}
