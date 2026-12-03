// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// An exception thrown when a test is skipped via `skip()`.
class TestSkipped implements Exception {
  final String message;

  TestSkipped(this.message);

  @override
  String toString() => message;
}
