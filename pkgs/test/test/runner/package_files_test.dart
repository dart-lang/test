// Copyright (c) 2027, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:test_descriptor/test_descriptor.dart' as d;

import '../io.dart';

void main() {
  setUpAll(precompileTestExecutable);

  test('resolves the suite package root when run from a workspace', () async {
    final files = PackageFiles.current;
    final bytes = await files.read(Uri.parse('/lib/test.dart'));
    expect(bytes, isNotEmpty);
    expect(await files.read(Uri.parse('package:test/test.dart')), bytes);
  });

  test('fails promptly when the runner does not support file reads', () async {
    await runZoned(
      () => expectLater(
        PackageFiles.current.read(Uri.parse('fixture')),
        throwsUnsupportedError,
      ),
      zoneValues: {#test.runner.supportsPackageFiles: false},
    );
  });

  for (final platform in ['vm', 'chrome']) {
    test('reads fixtures through the runner on $platform', () async {
      await d.dir('test', [
        d.dir('.dart_tool'),
        d.file('empty'),
        d.dir('nested', [
          d.file('data file.bin', [0, 255, 128, 42]),
          d.file('fixture_test.dart', r'''
            import 'package:test/test.dart';

            void main() {
              final files = PackageFiles.current;
              test('reads files concurrently relative to the suite and root', () async {
                final results = await Future.wait([
                  files.read(Uri.parse('data%20file.bin')),
                  files.read(Uri.parse('../empty')),
                  files.read(Uri.parse('/nested/data%20file.bin')),
                  files.read(Uri.parse('missing')),
                ]);
                expect(results[0], [0, 255, 128, 42]);
                expect(results[1], isEmpty);
                expect(results[2], results[0]);
                expect(results[3], isNull);
              });

              test('resolves package URIs on the runner', () async {
                final bytes = await files.read(Uri.parse('package:fixture/data%20file.bin'));
                expect(bytes, [0, 255, 128, 42]);
              });

              test('forwards errors and keeps the test channel open', () async {
                for (final (path, message) in [
                  ('file:///data', 'Expected a path or package URI'),
                  ('//host/file', 'Expected a path or package URI'),
                  ('data?query', 'Expected a path or package URI'),
                  ('data#fragment', 'Expected a path or package URI'),
                  ('../../../outside', 'outside the package'),
                  ('..', 'Expected a regular file'),
                  ('package:unknown_package/data', 'Could not resolve'),
                ]) {
                  await expectLater(
                    files.read(Uri.parse(path)),
                    throwsA(isA<Exception>().having(
                      (e) => e.toString(), 'message', contains(message))),
                    reason: path,
                  );
                }
                expect(await files.read(Uri.parse('../empty')), isEmpty);
              });
            }
          '''),
        ]),
      ]).create();

      // The suite's package root and its library directory differ from
      // both the runner's workspace and its working directory.
      final root = Directory('${d.sandbox}/test');
      await savePackageConfig(
        PackageConfig([
          Package('fixture', root.uri, packageUriRoot: Uri.parse('nested/')),
        ]),
        root,
      );

      final result = await runTest([
        '-p',
        platform,
        'test/nested/fixture_test.dart',
      ]);
      expect(result.stdout, emitsThrough(contains('+3: All tests passed!')));
      await result.shouldExit(0);
    }, tags: platform == 'chrome' ? 'chrome' : null);
  }

  test('reports an error when called during test declaration', () async {
    await d.file('main_test.dart', r'''
      import 'package:test/scaffolding.dart';

      Future<void> main() async {
        await PackageFiles.current.read(Uri.parse('data'));
      }
    ''').create();
    final result = await runTest(['main_test.dart']);
    expect(result.stdout, emitsThrough(contains('requires a running test')));
    await result.shouldExit(1);
  });

  test(
    'rejects a link to a file outside the package',
    () async {
      await d.file('outside', 'outside').create();
      await d.dir('app', [
        d.file('link_test.dart', r'''
          import 'package:test/test.dart';

          void main() {
            test('outside link', () async {
              await expectLater(
                PackageFiles.current.read(Uri.parse('link')),
                throwsA(isA<Exception>().having(
                  (e) => e.toString(), 'message', contains('outside the package'))),
              );
            });
          }
        '''),
      ]).create();
      await Link('${d.sandbox}/app/link').create('../outside');

      final result = await runTest([
        'link_test.dart',
      ], workingDirectory: '${d.sandbox}/app');
      await result.shouldExit(0);
    },
    onPlatform: {
      'windows': const Skip('Creating links requires special permissions.'),
    },
  );
}
