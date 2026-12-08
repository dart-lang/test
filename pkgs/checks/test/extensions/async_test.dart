// Copyright (c) 2022, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:async/async.dart';
import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../test_shared.dart';

void main() {
  group('FutureChecks', () {
    group('completes', () {
      test('succeeds for a future that completes to a value', () async {
        await check(_futureSuccess()).completes(.it()..equals(42));
      });
      test('rejects futures which complete as errors', () async {
        await check(_futureFail()).isRejectedByAsync(
          .it()..completes(.it()..equals(1)),
          actual: ['a future that completes as an error'],
          which: ['threw <UnimplementedError> at:', '  fake trace'],
        );
      });
      test('can be described', () async {
        await check(
          Condition.it<Future>()..completes(),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  completes to a value']),
        );
        await check(
          Condition.it<Future>()..completes(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  completes to <42>']));
      });
      test(
        'allows async expectation on subject extracted synchronously',
        () async {
          final condition = Condition.it<List<Future<int>>>()
            ..has('first', (l) => l.first).completes(.it()..equals(42));
          final failure1 = await condition.softCheck([Future.value(42)]);
          check(failure1).isNull;
          final failure2 = await condition.softCheck([Future.value(0)]);
          check(failure2).isNotNull();
        },
      );
      test('returns Future<Subject> and can be awaited', () async {
        (await check(_futureSuccess()).completes()).equals(42);
      });
    });

    group('throws', () {
      test(
        'succeeds for a future that compeletes to an error of the expected type',
        () async {
          await check(_futureFail()).throws<UnimplementedError>(
            .it()..has('message', (p0) => p0.message).isNull,
          );
        },
      );
      test('fails for futures that complete to a value', () async {
        await check(_futureSuccess()).isRejectedByAsync(
          .it()..throws(),
          actual: ['completed to <42>'],
          which: ['did not throw'],
        );
      });
      test(
        'failes for futures that complete to an error of the wrong type',
        () async {
          await check(_futureFail()).isRejectedByAsync(
            .it()..throws<StateError>(),
            actual: ['completed to error <UnimplementedError>'],
            which: [
              'threw an exception that is not a StateError at:',
              '  fake trace',
            ],
          );
        },
      );
      test('can be described', () async {
        await check(
          Condition.it<Future<void>>()..throws(),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  completes to an error']),
        );
        await check(
          Condition.it<Future<void>>()..throws<StateError>(),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  completes to an error of type StateError']),
        );
      });
      test('returns Future<Subject> and can be awaited', () async {
        (await check(_futureFail()).throws<UnimplementedError>())
            .has('message', (p0) => p0.message)
            .isNull;
      });
    });

    group('doesNotComplete', () {
      test('succeeds for a Future that never completes', () async {
        check(Completer<void>().future).doesNotComplete;
      });
      test('fails for a Future that completes as a value', () async {
        Object? testFailure;
        runZonedGuarded(
          () {
            final completer = Completer<String>();
            check(completer.future).doesNotComplete;
            completer.complete('value');
          },
          (e, st) {
            testFailure = e;
          },
        );
        await pumpEventQueue();
        check(testFailure)
            .isA<TestFailure>()
            .has('message', (f) => f.message)
            .isNotNull()
            .equals('''
Expected: a Future<String> that:
  does not complete
Actual: a future that completed to 'value\'''');
      });
      test('fails for a Future that completes as an error', () async {
        Object? testFailure;
        runZonedGuarded(
          () {
            final completer = Completer<String>();
            check(completer.future).doesNotComplete;
            completer.completeError(
              'error',
              StackTrace.fromString('fake trace'),
            );
          },
          (e, st) {
            testFailure = e;
          },
        );
        await pumpEventQueue();
        check(testFailure)
            .isA<TestFailure>()
            .has('message', (f) => f.message)
            .isNotNull()
            .equals('''
Expected: a Future<String> that:
  does not complete
Actual: a future that completed as an error
Which: threw 'error' at:
  fake trace''');
      });
      test('can be described', () async {
        await check(
          Condition.it<Future<void>>()..doesNotComplete,
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  does not complete']));
      });
    });
  });

  group('StreamChecks', () {
    group('emits', () {
      test('succeeds for a stream that emits a value', () async {
        await check(_countingStream(5)).emits(.it()..equals(0));
      });
      test('fails for a stream that closes without emitting', () async {
        await check(_countingStream(0)).isRejectedByAsync(
          .it()..emits(),
          actual: ['a stream that closed'],
          which: ['did not emit a value'],
        );
      });
      test('fails for a stream that emits an error', () async {
        await check(_countingStream(1, errorAt: 0)).isRejectedByAsync(
          .it()..emits(),
          actual: [
            'a stream that emitted error <UnimplementedError: Error at 1>',
          ],
          which: ['emitted an error instead of a value at:', '  fake trace'],
        );
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<void>>()..emits(),
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  emits a value']));
        await check(
          Condition.it<StreamQueue<int>>()..emits(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  emits <42>']));
      });
      test('does not consume error', () async {
        final queue = _countingStream(1, errorAt: 0);
        await (Condition.it<StreamQueue<int>>()..emits()).softCheck(queue);
        await check(queue).emitsError();
      });
      test('returns Future<Subject> and can be awaited', () async {
        (await check(_countingStream(5)).emits()).equals(0);
      });
    });

    group('emitsError', () {
      test('succeeds for a stream that emits an error', () async {
        await check(
          _countingStream(1, errorAt: 0),
        ).emitsError<UnimplementedError>();
      });
      test(
        'fails for a stream that closes without emitting an error',
        () async {
          await check(_countingStream(0)).isRejectedByAsync(
            .it()..emitsError(),
            actual: ['a stream that closed'],
            which: ['did not emit an error'],
          );
        },
      );
      test('fails for a stream that emits value', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..emitsError(),
          actual: ['a stream that emitted <0>'],
          which: ['emitted a value instead of an error'],
        );
      });
      test(
        'fails for a stream that emits an error of the incorrect type',
        () async {
          await check(_countingStream(1, errorAt: 0)).isRejectedByAsync(
            .it()..emitsError<StateError>(),
            actual: [
              'a stream that emitted error <UnimplementedError: Error at 1>',
            ],
            which: [
              'emitted an error which is not StateError at:',
              '  fake trace',
            ],
          );
        },
      );
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<void>>()..emitsError(),
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  emits an error']));
        await check(
          Condition.it<StreamQueue<void>>()..emitsError<StateError>(),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  emits an error of type StateError']),
        );
        await check(
          Condition.it<StreamQueue<void>>()..emitsError<StateError>(
            .it()..has('message', (e) => e.message).equals('foo'),
          ),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            "  emits an error of type StateError that has message: 'foo'",
          ]),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(1);
        await (Condition.it<StreamQueue<int>>()..emitsError()).softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('returns Future<Subject> and can be awaited', () async {
        (await check(
              _countingStream(1, errorAt: 0),
            ).emitsError<UnimplementedError>())
            .has('message', (e) => e.message)
            .equals('Error at 1');
      });
    });

    group('emitsThrough', () {
      test(
        'succeeds for a stream that eventuall emits a matching value',
        () async {
          await check(_countingStream(5)).emitsThrough(.it()..equals(4));
        },
      );
      test(
        'fails for a stream that closes without emitting a matching value',
        () async {
          await check(_countingStream(4)).isRejectedByAsync(
            .it()..emitsThrough(.it()..equals(5)),
            actual: ['a stream that closed after emitting [0, 1, 2, 3]'],
            which: ['did not emit a matching value'],
          );
        },
      );
      test('lists only the first 25 values of a long stream', () async {
        await check(
          StreamQueue(Stream.fromIterable(List.filled(30, 0))),
        ).isRejectedByAsync(
          .it()..emitsThrough(.it()..equals(1)),
          actual: [
            'a stream that closed after emitting 30 values, starting with '
                '${List.filled(25, 0)}',
          ],
          which: ['did not emit a matching value'],
        );
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<int>>()..emitsThrough(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            '  emits any values then emits a value that:',
            '    equals <42>',
          ]),
        );
      });
      test('can be described when condition is async', () async {
        await check(
          Condition.it<StreamQueue<Future<int>>>()
            ..emitsThrough(.it()..completes()),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            '  emits any values then emits a value satisfying an asynchronous '
                'condition',
          ]),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(1);
        await (Condition.it<StreamQueue<int>>()
              ..emitsThrough(.it()..equals(42)))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('consumes events', () async {
        final queue = _countingStream(3);
        await check(queue).emitsThrough(.it()..equals(1));
        await check(queue).emits(.it()..equals(2));
      });
    });

    group('emitsInOrder', () {
      test('succeeds for happy case', () async {
        await check(_countingStream(2)).inOrder([
          .it()..emits(.it()..equals(0)),
          .it()..emits(.it()..equals(1)),
          .it()..isDone,
        ]);
      });
      test('reports which condition failed', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..inOrder([.it()..emits(), .it()..emits()]),
          actual: ['a stream'],
          which: [
            'satisfied 1 conditions then',
            'failed to satisfy the condition at index 1',
            'because it:',
            '  Actual: a stream that closed',
            '  Which: did not emit a value',
          ],
        );
      });
      test('nestes the report for deep failures', () async {
        await check(_countingStream(2)).isRejectedByAsync(
          .it()..inOrder([.it()..emits(), .it()..emits(.it()..equals(2))]),
          actual: ['a stream'],
          which: [
            'satisfied 1 conditions then',
            'failed to satisfy the condition at index 1',
            'because it:',
            '  Actual: emits <1>',
            '  Which: is not equal',
          ],
        );
      });
      test('gets described with the number of conditions', () async {
        await check(
          Condition.it<StreamQueue<int>>()..inOrder([.it(), .it()]),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  satisfies 2 conditions in order']),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(3);
        await (Condition.it<StreamQueue<int>>()..inOrder([
              .it()..emits(.it()..equals(0)),
              .it()..emits(.it()..equals(1)),
              .it()..emits(.it()..equals(42)),
            ]))
            .softCheck(queue);
        await check(queue).inOrder([
          .it()..emits(.it()..equals(0)),
          .it()..emits(.it()..equals(1)),
          .it()..emits(.it()..equals(2)),
          .it()..isDone,
        ]);
      });
      test('consumes events', () async {
        final queue = _countingStream(3);
        await check(queue).inOrder([.it()..emits(), .it()..emits()]);
        await check(queue).emits(.it()..equals(2));
      });
    });

    group('inAnyOrder', () {
      test('succeeds for empty conditions', () async {
        final queue = _countingStream(1);
        await check(queue).inAnyOrder([]);
        await check(queue).emits(.it()..equals(0));
      });
      test('succeeds for single condition', () async {
        await check(
          _countingStream(1),
        ).inAnyOrder([.it()..emits(.it()..equals(0))]);
      });
      test('succeeds for happy case in any order', () async {
        await check(_countingStream(3)).inAnyOrder([
          .it()..emits(.it()..equals(2)),
          .it()..emits(.it()..equals(0)),
          .it()..emits(.it()..equals(1)),
        ]);
      });
      test('succeeds for duplicate conditions', () async {
        final queue = StreamQueue(Stream.fromIterable([1, 2, 1]));
        await check(queue).inAnyOrder([
          .it()..emits(.it()..equals(1)),
          .it()..emits(.it()..equals(1)),
          .it()..emits(.it()..equals(2)),
        ]);
        await check(queue).isDone;
      });
      test('succeeds with emitsError and isDone', () async {
        await check(
          _countingStream(1, errorAt: 0),
        ).inAnyOrder([.it()..isDone, .it()..emitsError<UnimplementedError>()]);
      });
      test('fails when no ordering satisfies all conditions', () async {
        await check(_countingStream(2)).isRejectedByAsync(
          .it()..inAnyOrder([
            .it()..emits(.it()..equals(0)),
            .it()..emits(.it()..equals(2)),
          ]),
          actual: ['a stream'],
          which: [
            'did not satisfy all conditions in any order',
            'after satisfying 1 condition, '
                'failed to satisfy the condition at index 1 because it:',
            '  Actual: emits <1>',
            '  Which: is not equal',
          ],
        );
      });
      test('prefers a condition that never matched in any ordering', () async {
        await check(
          StreamQueue(Stream.fromIterable([1, 0, 2])),
        ).isRejectedByAsync(
          .it()..inAnyOrder([
            .it()..emits(.it()..equals(0)),
            .it()..emits(.it()..equals(99)),
            .it()..emits(.it()..equals(1)),
          ]),
          actual: ['a stream'],
          which: [
            'did not satisfy all conditions in any order',
            'after satisfying 2 conditions, '
                'failed to satisfy the condition at index 1 because it:',
            '  Actual: emits <2>',
            '  Which: is not equal',
          ],
        );
      });
      test('reports a failure when all conditions match individually but not '
          'together', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..inAnyOrder([
            .it()..emits(.it()..equals(0)),
            .it()..emits(.it()..equals(0)),
          ]),
          actual: ['a stream'],
          which: [
            'did not satisfy all conditions in any order',
            'after satisfying 1 condition, '
                'failed to satisfy the condition at index 0 because it:',
            '  Actual: a stream that closed',
            '  Which: did not emit a value',
          ],
        );
      });
      test('fails when no condition matches at the start', () async {
        await check(_countingStream(2)).isRejectedByAsync(
          .it()..inAnyOrder([
            .it()..emits(.it()..equals(10)),
            .it()..emits(.it()..equals(20)),
          ]),
          actual: ['a stream'],
          which: [
            'did not satisfy all conditions in any order',
            'failed to satisfy the condition at index 0 because it:',
            '  Actual: emits <0>',
            '  Which: is not equal',
          ],
        );
      });
      test('fails for stream that closes early', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..inAnyOrder([
            .it()..emits(.it()..equals(0)),
            .it()..emits(.it()..equals(1)),
          ]),
          actual: ['a stream'],
          which: [
            'did not satisfy all conditions in any order',
            'after satisfying 1 condition, '
                'failed to satisfy the condition at index 1 because it:',
            '  Actual: a stream that closed',
            '  Which: did not emit a value',
          ],
        );
      });
      test('gets described with the number of conditions', () async {
        await check(
          Condition.it<StreamQueue<int>>()..inAnyOrder([.it(), .it()]),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  satisfies 2 conditions in any order']),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(3);
        await (Condition.it<StreamQueue<int>>()..inAnyOrder([
              .it()..emits(.it()..equals(0)),
              .it()..emits(.it()..equals(42)),
            ]))
            .softCheck(queue);
        await check(queue).inOrder([
          .it()..emits(.it()..equals(0)),
          .it()..emits(.it()..equals(1)),
          .it()..emits(.it()..equals(2)),
          .it()..isDone,
        ]);
      });
      test('consumes events', () async {
        final queue = _countingStream(3);
        await check(queue).inAnyOrder([
          .it()..emits(.it()..equals(1)),
          .it()..emits(.it()..equals(0)),
        ]);
        await check(queue).emits(.it()..equals(2));
      });
      test('chooses ordering that consumes the most events', () async {
        final queue = _countingStream(4);
        await check(queue).inAnyOrder([
          .it()..emits(.it()..equals(0)),
          .it()..mayEmitMultiple(.it()..isLessThan(3)),
        ]);
        await check(queue).emits(.it()..equals(3));
      });
      test('succeeds for many non-overlapping conditions', () async {
        final queue = _countingStream(15);
        await check(queue).inAnyOrder([
          for (var i = 14; i >= 0; i--) .it()..emits(.it()..equals(i)),
        ]);
        await check(queue).isDone;
      });
      test(
        'bails out without consuming events when overlapping conditions exceed '
        'attempt limit',
        () async {
          final queue = _countingStream(8);
          await check(queue).isRejectedByAsync(
            .it()..inAnyOrder([
              for (var i = 0; i < 8; i++)
                .it()..emits(.it()..isGreaterOrEqual(0)),
            ]),
            actual: ['a stream'],
            which: [
              'exceeded the limit of 10000 condition checks while trying '
                  'orderings; use fewer overlapping conditions',
            ],
          );
          await check(queue).emits(.it()..equals(0));
        },
      );
    });

    group('neverEmits', () {
      test(
        'succeeds for a stream that closes without emitting a matching value',
        () async {
          await check(_countingStream(5)).neverEmits(.it()..equals(5));
        },
      );
      test('fails for a stream that emits a matching value', () async {
        await check(_countingStream(6)).isRejectedByAsync(
          .it()..neverEmits(.it()..equals(5)),
          actual: ['a stream that emitted [0, 1, 2, 3, 4, 5]'],
          which: ['emitted a matching value at index 5: <5>'],
        );
      });
      test('lists only the first 25 values of a long stream', () async {
        await check(
          StreamQueue(Stream.fromIterable([...List.filled(29, 0), 1])),
        ).isRejectedByAsync(
          .it()..neverEmits(.it()..equals(1)),
          actual: [
            'a stream that emitted 30 values, starting with '
                '${List.filled(25, 0)}',
          ],
          which: ['emitted a matching value at index 29: <1>'],
        );
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<int>>()..neverEmits(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  never emits a value that:', '    equals <42>']),
        );
      });
      test('can be described when condition is async', () async {
        await check(
          Condition.it<StreamQueue<Future<int>>>()
            ..neverEmits(.it()..completes()),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            '  never emits a value satisfying an asynchronous condition',
          ]),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(2);
        await (Condition.it<StreamQueue<int>>()..neverEmits(.it()..equals(1)))
            .softCheck(queue);
        await check(queue).inOrder([
          .it()..emits(.it()..equals(0)),
          .it()..emits(.it()..equals(1)),
          .it()..isDone,
        ]);
      });
    });

    group('mayEmit', () {
      test('succeeds for a stream that emits a matching value', () async {
        await check(_countingStream(1)).mayEmit(.it()..equals(0));
      });
      test('succeeds for a stream that emits an error', () async {
        await check(_countingStream(1, errorAt: 0)).mayEmit(.it()..equals(0));
      });
      test('succeeds for a stream that closes', () async {
        await check(_countingStream(0)).mayEmit(.it()..equals(42));
      });
      test('consumes a matching event', () async {
        final queue = _countingStream(2);
        await (Condition.it<StreamQueue<int>>()..mayEmit(.it()..equals(0)))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(1));
      });
      test('consumes a matching async event', () async {
        final queue = StreamQueue(Stream.value(Future.value(1)));
        await (Condition.it<StreamQueue<Future<int>>>()
              ..mayEmit(.it()..completes(.it()..equals(1))))
            .softCheck(queue);
        await check(queue).isDone;
      });
      test('does not consume a non-matching event', () async {
        final queue = _countingStream(2);
        await (Condition.it<StreamQueue<int>>()..mayEmit(.it()..equals(1)))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('does not consume an error', () async {
        final queue = _countingStream(1, errorAt: 0);
        await (Condition.it<StreamQueue<int>>()..mayEmit(.it()..equals(0)))
            .softCheck(queue);
        await check(queue).emitsError<UnimplementedError>(
          .it()..has('message', (e) => e.message).equals('Error at 1'),
        );
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<int>>()..mayEmit(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  may emit a value that:', '    equals <42>']),
        );
      });
      test('can be described when condition is async', () async {
        await check(
          Condition.it<StreamQueue<Future<int>>>()..mayEmit(.it()..completes()),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            '  may emit a value satisfying an asynchronous condition',
          ]),
        );
      });
    });

    group('mayEmitMultiple', () {
      test('succeeds for a stream that emits a matching value', () async {
        await check(_countingStream(1)).mayEmitMultiple(.it()..equals(0));
      });
      test('succeeds for a stream that emits an error', () async {
        await check(
          _countingStream(1, errorAt: 0),
        ).mayEmitMultiple(.it()..equals(0));
      });
      test('succeeds for a stream that closes', () async {
        await check(_countingStream(0)).mayEmitMultiple(.it()..equals(42));
      });
      test('consumes matching events', () async {
        final queue = _countingStream(3);
        await (Condition.it<StreamQueue<int>>()
              ..mayEmitMultiple(.it()..isLessThan(2)))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(2));
      });
      test('consumes no events if no events match', () async {
        final queue = _countingStream(2);
        await (Condition.it<StreamQueue<int>>()
              ..mayEmitMultiple(.it()..isLessThan(0)))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('does not consume an error', () async {
        final queue = _countingStream(1, errorAt: 0);
        await (Condition.it<StreamQueue<int>>()
              ..mayEmitMultiple(.it()..equals(0)))
            .softCheck(queue);
        await check(queue).emitsError<UnimplementedError>(
          .it()..has('message', (e) => e.message).equals('Error at 1'),
        );
      });
      test('consumes a matching async event', () async {
        final queue = StreamQueue(Stream.value(Future.value(1)));
        await (Condition.it<StreamQueue<Future<int>>>()
              ..mayEmitMultiple(.it()..completes(.it()..equals(1))))
            .softCheck(queue);
        await check(queue).isDone;
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<int>>()..mayEmitMultiple(.it()..equals(42)),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  may emit a value that:', '    equals <42>']),
        );
      });
      test('can be described when condition is async', () async {
        await check(
          Condition.it<StreamQueue<Future<int>>>()
            ..mayEmitMultiple(.it()..completes()),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals([
            '  may emit a value satisfying an asynchronous condition',
          ]),
        );
      });
    });

    group('isDone', () {
      test('succeeds for an empty stream', () async {
        await check(_countingStream(0)).isDone;
      });
      test('fails for a stream that emits a value', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..isDone,
          actual: ['a stream that emitted <0>'],
          which: ['emitted a value before closing'],
        );
      });
      test('fails for a stream that emits an error', () async {
        final controller = StreamController<void>();
        controller.addError('sad', StackTrace.fromString('fake trace'));
        await check(StreamQueue(controller.stream)).isRejectedByAsync(
          .it()..isDone,
          actual: ["a stream that emitted error 'sad'"],
          which: ['emitted an error before closing at:', '  fake trace'],
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(1);
        await (Condition.it<StreamQueue<int>>()..isDone).softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('can be described', () async {
        await check(
          Condition.it<StreamQueue<int>>()..isDone,
        ).hasAsyncDescriptionWhich(.it()..deepEquals(['  is done']));
      });
    });

    group('emitsAnyOf', () {
      test('succeeds for a stream that matches one condition', () async {
        await check(_countingStream(1)).anyOf([
          .it()..emits(.it()..equals(42)),
          .it()..emits(.it()..equals(0)),
        ]);
      });
      test('fails for a stream that matches no conditions', () async {
        await check(_countingStream(0)).isRejectedByAsync(
          .it()..anyOf([.it()..emits(), .it()..emitsThrough(.it()..equals(1))]),
          actual: ['a stream'],
          which: [
            'failed to satisfy any condition',
            'failed the condition at index 0 because it:',
            '  Actual: a stream that closed',
            '  Which: did not emit a value',
            'failed the condition at index 1 because it:',
            '  Actual: a stream that closed',
            '  Which: did not emit a matching value',
          ],
        );
      });
      test('includes nested details for nested failures', () async {
        await check(_countingStream(1)).isRejectedByAsync(
          .it()..anyOf([
            .it()..emits(.it()..equals(42)),
            .it()..emitsThrough(.it()..equals(10)),
          ]),
          actual: ['a stream'],
          which: [
            'failed to satisfy any condition',
            'failed the condition at index 0 because it:',
            '  Actual: emits <0>',
            '  Which: is not equal',
            'failed the condition at index 1 because it:',
            '  Actual: a stream that closed after emitting [0]',
            '  Which: did not emit a matching value',
          ],
        );
      });
      test('gets described with the number of conditions', () async {
        await check(
          Condition.it<StreamQueue<int>>()
            ..anyOf([.it()..emits(), .it()..emits()]),
        ).hasAsyncDescriptionWhich(
          .it()..deepEquals(['  satisfies any of 2 conditions']),
        );
      });
      test('uses a transaction', () async {
        final queue = _countingStream(1);
        await (Condition.it<StreamQueue<int>>()..anyOf([
              .it()..emits(.it()..equals(10)),
              .it()..emitsThrough(.it()..equals(42)),
            ]))
            .softCheck(queue);
        await check(queue).emits(.it()..equals(0));
      });
      test('consumes events', () async {
        final queue = _countingStream(3);
        await check(queue).anyOf([
          .it()..emits(.it()..equals(1)),
          .it()..emitsThrough(.it()..equals(1)),
        ]);
        await check(queue).emits(.it()..equals(2));
      });
    });
  });

  group('FutureSubjectExtension', () {
    test('which', () async {
      await check(_futureSuccess()).completes().which(.it()..equals(42));
    });
  });

  group('StreamQueueWrap', () {
    test('can wrap streams in a queue', () async {
      await check(Stream.value(1)).withQueue.emits();
    });
  });
}

Future<int> _futureSuccess() => Future.microtask(() => 42);

Future<int> _futureFail() =>
    Future.error(UnimplementedError(), StackTrace.fromString('fake trace'));

StreamQueue<int> _countingStream(int count, {int? errorAt}) => StreamQueue(
  Stream.fromIterable(
    Iterable<int>.generate(count, (index) {
      if (index == errorAt) {
        Error.throwWithStackTrace(
          UnimplementedError('Error at $count'),
          StackTrace.fromString('fake trace'),
        );
      }
      return index;
    }),
  ),
);
