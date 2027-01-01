// Copyright (c) 2027, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:stream_channel/stream_channel.dart';

import '../backend/invoker.dart';
import '../backend/remote_exception.dart';

/// Access to test data on the machine running `dart test`.
///
/// The runner reads the files, so the same test can load fixtures on the VM
/// and in a browser without importing `dart:io`.
final class PackageFiles {
  /// The files available to the current test suite.
  static final current = PackageFiles._();

  PackageFiles._();

  /// Reads the bytes of the file at [uri], or returns `null` if it is missing.
  ///
  /// A relative URI such as `Uri.parse('data/example.txt')` is resolved
  /// relative to the test suite entrypoint, even when called from a helper.
  /// A leading slash, as in `Uri.parse('/test/data/example.txt')`, starts
  /// at the suite's package root. For suites outside a configured package,
  /// the root is the runner's working directory if it contains the suite,
  /// or the suite's directory otherwise.
  ///
  /// The runner resolves `package:` URIs using the package configuration
  /// for the suite.
  ///
  /// The file must be within the suite's package or, for a `package:` URI,
  /// within the referenced package's public library directory. Authorities,
  /// queries, fragments, and other URI schemes are unsupported.
  ///
  /// Throws if the URI is invalid, the file can't be read, or this is called
  /// outside a running test, setup, or teardown callback in `dart test`.
  Future<Uint8List?> read(Uri uri) async {
    if (Invoker.current == null) {
      throw StateError('PackageFiles.read() requires a running test.');
    }
    final channel = Zone.current[#test.runner.test_channel] as MultiChannel?;
    // An older runner would silently ignore the request.
    if (channel == null ||
        Zone.current[#test.runner.supportsPackageFiles] != true) {
      throw UnsupportedError('This test runner does not support PackageFiles.');
    }

    final response = channel.virtualChannel();
    channel.sink.add({
      'type': 'read-package-file',
      'url': uri.toString(),
      'channel': response.id,
    });
    switch (await response.stream.single) {
      case {'type': 'data', 'data': final String? data}:
        return data == null ? null : base64Decode(data);
      case {'type': 'error', 'error': final Map encoded}:
        final error = RemoteException.deserialize(encoded);
        Error.throwWithStackTrace(error.error, error.stackTrace);
      default:
        throw StateError('Unexpected response from the test runner.');
    }
  }
}
