// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:async/async.dart';
import 'package:test/test.dart';
import 'package:test_core/src/runner/console.dart';

void main() {
  late StreamController<String> stdinController;
  late StreamQueue<String> stdinLines;
  late StringBuffer stdoutBuffer;
  late Console console;

  setUp(() {
    stdinController = StreamController<String>();
    stdinLines = StreamQueue(stdinController.stream);
    stdoutBuffer = StringBuffer();
    console = Console(
      color: false,
      stdinLines: stdinLines,
      stdout: stdoutBuffer,
    );
    addTearDown(() async {
      await stdinLines.cancel(immediate: true);
      await stdinController.close();
    });
  });

  test('stopping an active console twice writes only one newline', () {
    console.stop();
    expect(stdoutBuffer.toString(), '');

    console.start();
    expect(stdoutBuffer.toString(), '> ');

    console.stop();
    expect(stdoutBuffer.toString(), '> \n');

    console.stop();
    expect(stdoutBuffer.toString(), '> \n');
  });

  test('can restart and run commands after stopping', () async {
    var pinged = Completer<void>();
    console.registerCommand('ping', 'Ping', pinged.complete);

    console.start();
    expect(stdoutBuffer.toString(), '> ');

    console.stop();
    expect(stdoutBuffer.toString(), '> \n');

    console.start();
    expect(stdoutBuffer.toString(), '> \n> ');

    stdinController.add('ping');
    await pinged.future;
    await pumpEventQueue();
    expect(stdoutBuffer.toString(), '> \n> > ');

    console.stop();
    console.stop();
    expect(stdoutBuffer.toString(), '> \n> > \n');
  });

  test(
    'stopping after restarting synchronously still cancels the new prompt',
    () async {
      console.start();
      console.stop();
      console.start();
      await pumpEventQueue();

      console.stop();
      expect(stdoutBuffer.toString(), '> \n> \n');
    },
  );
}
