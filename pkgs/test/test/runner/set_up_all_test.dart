// Copyright (c) 2015, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:test_descriptor/test_descriptor.dart' as d;

import '../io.dart';

void main() {
  setUpAll(precompileTestExecutable);

  test('an error causes the run to fail', () async {
    await d.file('test.dart', r'''
        import 'package:test/test.dart';

        void main() {
          setUpAll(() => throw "oh no");

          test("test", () {});
        }
        ''').create();

    var test = await runTest(['test.dart']);
    expect(test.stdout, emitsThrough(contains('-1: (setUpAll) [E]')));
    expect(test.stdout, emitsThrough(contains('-1: Some tests failed.')));
    await test.shouldExit(1);
  });

  test("doesn't run if no tests in the group are selected", () async {
    await d.file('test.dart', r'''
        import 'package:test/test.dart';

        void main() {
          group("with setUpAll", () {
            setUpAll(() => throw "oh no");

            test("test", () {});
          });

          group("without setUpAll", () {
            test("test", () {});
          });
        }
        ''').create();

    var test = await runTest(['test.dart', '--name', 'without']);
    expect(test.stdout, neverEmits(contains('(setUpAll)')));
    await test.shouldExit(0);
  });

  test("doesn't run if no tests in the group match the platform", () async {
    await d.file('test.dart', r'''
        import 'package:test/test.dart';

        void main() {
          group("group1", () {
            setUpAll(() => throw "oh no");

            test("with", () {}, testOn: "browser");
          });

          group("group2", () {
            test("without", () {});
          });
        }
        ''').create();

    var test = await runTest(['test.dart']);
    expect(test.stdout, neverEmits(contains('(setUpAll)')));
    await test.shouldExit(0);
  });

  test("doesn't run if the group doesn't match the platform", () async {
    await d.file('test.dart', r'''
        import 'package:test/test.dart';

        void main() {
          group("group1", () {
            setUpAll(() => throw "oh no");

            test("with", () {});
          }, testOn: "browser");

          group("group2", () {
            test("without", () {});
          });
        }
        ''').create();

    var test = await runTest(['test.dart']);
    expect(test.stdout, neverEmits(contains('(setUpAll)')));
    await test.shouldExit(0);
  });

  test('does not fail with asserts enabled - issue #2498', () async {
    await d.file('test.dart', r'''
        import 'package:test/test.dart';

        void main() {
          setUpAll(() {});

          test("test", () {});
        }
        ''').create();

    var test = await runTest(['test.dart'], vmArgs: ['--enable-asserts']);
    await test.shouldExit(0);
  });

  group('printOnFailure', () {
    test('in setUpAll prints when a test fails', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
            });

            test('fails', () {
              fail('fail');
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, emitsThrough(contains('setUpAll context')));
      await test.shouldExit(1);
    });

    test('in setUpAll does not print when tests pass', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
            });

            test('passes', () {});
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, neverEmits(contains('setUpAll context')));
      await test.shouldExit(0);
    });

    test('in nested setUpAll callbacks prints for the failing test', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            group('outer', () {
              setUpAll(() {
                printOnFailure('outer context');
              });

              group('inner', () {
                setUpAll(() {
                  printOnFailure('inner context');
                });

                test('fails', () {
                  fail('fail');
                });
              });
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, emitsThrough(contains('outer context')));
      expect(test.stdout, emitsThrough(contains('inner context')));
      await test.shouldExit(1);
    });

    test('in setUpAll does not print for tests in unrelated groups', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            group('with context', () {
              setUpAll(() {
                printOnFailure('group context');
              });

              test('passes', () {});
            });

            group('without context', () {
              test('fails', () {
                fail('fail');
              });
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, neverEmits(contains('group context')));
      await test.shouldExit(1);
    });

    test('in setUpAll prints when setUpAll itself fails', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
              throw 'oh no';
            });

            test('never runs', () {});
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, emitsThrough(contains('setUpAll context')));
      await test.shouldExit(1);
    });

    test('in setUpAll prints for each failing test', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
            });

            test('fails 1', () {
              fail('fail 1');
            });

            test('fails 2', () {
              fail('fail 2');
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, emitsThrough(contains('setUpAll context')));
      expect(test.stdout, emitsThrough(contains('setUpAll context')));
      await test.shouldExit(1);
    });

    test('in tearDownAll remains scoped to the tearDownAll test', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            group('group', () {
              test('fails', () {
                fail('fail');
              });

              tearDownAll(() {
                printOnFailure('tearDownAll context');
              });
            });
          }
          ''').create();

      // The tearDownAll succeeds, so its message must not be printed even
      // though a test in the group failed.
      var test = await runTest(['test.dart']);
      expect(test.stdout, neverEmits(contains('tearDownAll context')));
      await test.shouldExit(1);
    });

    test('in tearDownAll prints when tearDownAll fails', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            group('group', () {
              test('passes', () {});

              tearDownAll(() {
                printOnFailure('tearDownAll context');
                throw 'oh no';
              });
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      expect(test.stdout, emitsThrough(contains('tearDownAll context')));
      await test.shouldExit(1);
    });

    test('in setUpAll prints once when a test fails multiple times', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
            });

            test('fails multiple times', () {
              addTearDown(() {
                throw StateError('tearDown failure');
              });
              fail('test failure');
            });
          }
          ''').create();

      var test = await runTest(['test.dart']);
      var output = await test.stdoutStream().join('\n');
      expect('setUpAll context'.allMatches(output), hasLength(1));
      await test.shouldExit(1);
    });

    test('in setUpAll prints once per run when a test is retried', () async {
      await d.file('test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            setUpAll(() {
              printOnFailure('setUpAll context');
            });

            test('fails', () {
              fail('fail');
            }, retry: 1);
          }
          ''').create();

      var test = await runTest(['test.dart']);
      var output = await test.stdoutStream().join('\n');
      expect('setUpAll context'.allMatches(output), hasLength(2));
      await test.shouldExit(1);
    });
  });
}
