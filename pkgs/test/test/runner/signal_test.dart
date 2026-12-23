// Copyright (c) 2015, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

// Windows doesn't support sending signals.
@TestOn('vm && !windows')
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:test_core/src/util/io.dart';
import 'package:test_descriptor/test_descriptor.dart' as d;
import 'package:test_process/test_process.dart';

import '../io.dart';

String get _tempDir => p.join(d.sandbox, 'tmp');

// This test is inherently prone to race conditions. If it fails, it will likely
// do so flakily, but if it succeeds, it will succeed consistently. The tests
// represent a best effort to kill the test runner at certain times during its
// execution.
void main() {
  setUpAll(precompileTestExecutable);

  setUp(() => d.dir('tmp').create());

  group('during loading,', () {
    test('cleans up if killed while loading a VM test', () async {
      await d.file('test.dart', '''
void main() {
  print("in test.dart");
  // Spin for a long time so the test is probably killed while still loading.
  for (var i = 0; i < 100000000; i++) {}
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('in test.dart'));
      await signalAndQuit(test);

      expectTempDirEmpty();
    });

    test('cleans up if killed while loading a browser test', () async {
      await d.file('test.dart', 'void main() {}').create();

      var test = await _runTest(['-p', 'chrome', 'test.dart']);
      await expectLater(
        test.stdout,
        emitsThrough(endsWith('loading test.dart')),
      );
      await signalAndQuit(test);

      expectTempDirEmpty();
    }, tags: 'chrome');

    test('exits immediately if ^C is sent twice', () async {
      await d.file('test.dart', '''
void main() {
  print("in test.dart");
  while (true) {}
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('in test.dart'));
      test.signal(ProcessSignal.sigterm);

      // TODO(nweiz): Sending two signals in close succession can cause the
      // second one to be ignored, so we wait a bit before the second
      // one. Remove this hack when issue 23047 is fixed.
      await Future<void>.delayed(const Duration(seconds: 1));

      await signalAndQuit(test);

      expectTempDirEmpty();
    });
  });

  group('during test running', () {
    test('waits for a VM test to finish running', () async {
      await d.file('test.dart', '''
import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  tearDownAll(() {
    File("output_all").writeAsStringSync("ran tearDownAll");
  });

  tearDown(() => File("output").writeAsStringSync("ran tearDown"));

  test("test", () {
    print("running test");
    return Future.delayed(Duration(seconds: 1));
  });
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('running test'));
      await signalAndQuit(test);

      await d.file('output', 'ran tearDown').validate();
      await d.file('output_all', 'ran tearDownAll').validate();
      expectTempDirEmpty();
    });

    test('waits for an active tearDownAll to finish running', () async {
      await d.file('test.dart', '''
import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  tearDownAll(() async {
    print("running tearDownAll");
    await Future.delayed(Duration(seconds: 1));
    File("output").writeAsStringSync("ran tearDownAll");
  });

  test("test", () {});
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('running tearDownAll'));
      await signalAndQuit(test);

      await d.file('output', 'ran tearDownAll').validate();
      expectTempDirEmpty();
    });

    test('kills a browser test immediately', () async {
      await d.file('test.dart', '''
import 'dart:async';

import 'package:test/test.dart';

void main() {
  test("test", () {
    print("running test");

    // Allow an event loop to pass so the preceding print can be handled.
    return Future(() {
      // Loop forever so that if the test isn't stopped while running, it never
      // stops.
      while (true) {}
    });
  });
}
''').create();

      var test = await _runTest(['-p', 'chrome', 'test.dart']);
      await expectLater(test.stdout, emitsThrough('running test'));
      await signalAndQuit(test);

      expectTempDirEmpty();
    }, tags: 'chrome');

    test('kills a VM test immediately if ^C is sent twice', () async {
      await d.file('test.dart', '''
import 'package:test/test.dart';

void main() {
  test("test", () {
    print("running test");
    while (true) {}
  });
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('running test'));
      test.signal(ProcessSignal.sigterm);

      // TODO(nweiz): Sending two signals in close succession can cause the
      // second one to be ignored, so we wait a bit before the second
      // one. Remove this hack when issue 23047 is fixed.
      await Future<void>.delayed(const Duration(seconds: 1));
      await signalAndQuit(test);

      expectTempDirEmpty();
    });

    test('kills a VM test immediately on SIGHUP', () async {
      await d.file('test.dart', '''
import 'package:test/test.dart';

void main() {
  test("test", () {
    print("running test");
    while (true) {}
  });
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('running test'));
      test.signal(ProcessSignal.sighup);
      await test.shouldExit(129);
      await expectLater(test.stderr, emitsDone);

      expectTempDirEmpty();
    });

    test('ignores SIGHUP when run with nohup', () async {
      await d.file('test.dart', '''
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test("test", () async {
    expect(Process.killPid(pid, ProcessSignal.sighup), isTrue);
    // Give the runner time to handle the signal.
    await Future.delayed(Duration(seconds: 1));
  });
}
''').create();

      var test = await TestProcess.start(
        'nohup',
        [Platform.resolvedExecutable, ...await _testArgs()],
        workingDirectory: d.sandbox,
        environment: _environment,
      );
      await expectLater(
        test.stdout,
        emitsThrough(contains('All tests passed!')),
      );
      await test.shouldExit(0);

      expectTempDirEmpty();
    });

    test('causes expectAsync() to always throw an error immediately', () async {
      await d.file('test.dart', '''
import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  var expectAsyncThrewError = false;

  tearDown(() {
    File("output").writeAsStringSync(expectAsyncThrewError.toString());
  });

  test("test", () async {
    print("running test");

    await Future.delayed(Duration(seconds: 1));
    try {
      expectAsync0(() {});
    } catch (_) {
      expectAsyncThrewError = true;
    }
  });
}
''').create();

      var test = await _runTest(['test.dart']);
      await expectLater(test.stdout, emitsThrough('running test'));
      await signalAndQuit(test);

      await d.file('output', 'true').validate();
      expectTempDirEmpty();
    });

    test('cleans up if stdout is closed', () async {
      await d.file('test.dart', '''
import 'package:test/test.dart';

void main() {
  test("test", () async {
    while (true) {
      print("running test");
      await Future.delayed(Duration(milliseconds: 100));
    }
  });
}
''').create();

      // [TestProcess] always reads all of stdout, so it can't close it early.
      var process = await Process.start(
        Platform.resolvedExecutable,
        await _testArgs(),
        workingDirectory: d.sandbox,
        environment: _environment,
      );
      addTearDown(() => process.kill(ProcessSignal.sigkill));
      unawaited(process.stderr.drain<void>());

      // This stops listening after the first match, which closes stdout.
      await lineSplitter
          .bind(process.stdout)
          .firstWhere((line) => line.contains('running test'));
      expect(await process.exitCode, 255);

      expectTempDirEmpty();
    });
  });
}

/// The arguments for running `test.dart` without [runTest].
Future<List<String>> _testArgs() async => [
  '--packages=${await Isolate.packageConfig}',
  testExecutablePath,
  'test.dart',
];

/// The environment for running `test.dart` without [runTest].
Map<String, String> get _environment => {
  '_DART_TEST_TESTING': 'true',
  '_UNITTEST_TEMP_DIR': _tempDir,
};

Future<TestProcess> _runTest(List<String> args, {bool forwardStdio = false}) =>
    runTest(
      args,
      environment: {'_UNITTEST_TEMP_DIR': _tempDir},
      forwardStdio: forwardStdio,
    );

Future<void> signalAndQuit(TestProcess test) async {
  test.signal(ProcessSignal.sigterm);
  await test.shouldExit();
  await expectLater(test.stderr, emitsDone);
}

void expectTempDirEmpty() {
  var dir = Directory(_tempDir);
  var entries = dir.existsSync() ? dir.listSync() : const <FileSystemEntity>[];
  expect(entries, isEmpty);
}
