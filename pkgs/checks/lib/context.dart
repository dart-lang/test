// Copyright (c) 2022, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// {@canonicalFor checks.AsyncConditionDisallowed}
/// {@canonicalFor checks.CheckFailure}
/// {@canonicalFor checks.ConditionExtension}
/// {@canonicalFor checks.Context}
/// {@canonicalFor checks.ContextExtension}
/// {@canonicalFor checks.Extracted}
/// {@canonicalFor checks.FailureDetail}
/// {@canonicalFor checks.Rejection}
library;

export 'src/checks.dart'
    show
        AsyncConditionDisallowed,
        CheckFailure,
        Condition,
        ConditionExtension,
        Context,
        ContextExtension,
        Extracted,
        FailureDetail,
        Rejection,
        Subject;
export 'src/describe.dart'
    show escape, indent, literal, postfixLast, prefixFirst;
