// Copyright (c) 2015, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:test_api/backend.dart';
// ignore: implementation_imports
import 'package:test_core/src/executable.dart' as executable;
import 'package:test_core/src/runner/hack_register_platform.dart'; // ignore: implementation_imports
import 'package:test_core/src/util/io.dart'; // ignore: implementation_imports

import 'runner/browser/platform.dart';
import 'runner/node/platform.dart';

Future<void> main(List<String> args) async {
  registerPlatformPlugin([Runtime.nodeJS], NodePlatform.new);
  registerPlatformPlugin([
    Runtime.chrome,
    Runtime.edge,
    Runtime.firefox,
    Runtime.safari,
  ], BrowserPlatform.start);

  // Writing to stdout fails if the terminal or pipe it's connected to is closed.
  // The unhandled error terminates the program without a graceful shutdown, so
  // delete the temporary directory first.
  unawaited(
    stdout.done.onError((Object error, StackTrace stackTrace) {
      deleteRunnerTempDirectorySync();
      Error.throwWithStackTrace(error, stackTrace);
    }),
  );

  await executable.main(args, exitOnHangup: _shouldExitOnHangup());
}

/// Returns whether the runner should exit on SIGHUP, which it shouldn't if the
/// signal is ignored, for example because of `nohup`.
///
/// Watching an ignored signal with [ProcessSignal.watch] stops ignoring it, and
/// `dart:io` can't tell whether it's ignored.
bool _shouldExitOnHangup() {
  // The layout of [_SignalAction] is only known for these platforms.
  if (!Platform.isLinux && !Platform.isMacOS) return false;

  // The value of `SIG_IGN` on both Linux and macOS.
  const sigIgn = 1;

  final action = Struct.create<_SignalAction>();
  final signal = ProcessSignal.sighup.signalNumber;
  return _sigaction(signal, nullptr, action.address) == 0 &&
      action.handler.address != sigIgn;
}

/// Writes the current action for [signal] to [oldAction], and doesn't change it
/// if [action] is [nullptr].
@Native<Int Function(Int, Pointer<Void>, Pointer<_SignalAction>)>(
  symbol: 'sigaction',
  isLeaf: true,
)
external int _sigaction(
  int signal,
  Pointer<Void> action,
  Pointer<_SignalAction> oldAction,
);

/// The C type `struct sigaction`.
///
/// Only the handler is read, and it comes first on both Linux and macOS. The
/// rest is padding: the largest version is 152 bytes, on 64-bit Linux, and this
/// one is at least 256.
final class _SignalAction extends Struct {
  external Pointer<Void> handler;

  @Array(63)
  external Array<IntPtr> rest;
}
