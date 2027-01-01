// Copyright (c) 2016, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
@OnPlatform({'windows': Skip('https://github.com/dart-lang/test/issues/1617')})
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/src/runner/node/preamble.dart';
import 'package:test/test.dart';
import 'package:test_descriptor/test_descriptor.dart' as d;
import 'package:test_process/test_process.dart';

import '../io.dart';

void main() {
  setUpAll(precompileTestExecutable);

  group('browser tests', () {
    setUpAll(() async {
      await _precompileBrowserTest('test.dart');
    });

    test(
      'run a precompiled version of a test rather than recompiling',
      () async {
        var test = await runTest([
          '-p',
          'chrome',
          '--precompiled=precompiled/',
          'test.dart',
        ]);
        expect(
          test.stdout,
          containsInOrder(['+0: success', '+1: All tests passed!']),
        );
        await test.shouldExit(0);
      },
    );

    test('run two precompiled tests', () async {
      await _precompileBrowserTest('test_2.dart');
      var test = await runTest(concurrency: 2, [
        '-p',
        'chrome',
        '--precompiled=precompiled/',
        'test.dart',
        'test_2.dart',
      ]);
      expect(test.stdout, containsInOrder(['+2: All tests passed!']));
      await test.shouldExit(0);
    });

    test('suggests checking the build output for a missing script', () async {
      await d.dir('test', [d.file('missing.dart', 'void main() {}')]).create();
      var path = p.join('test', 'missing.dart');
      var output = p.join('precompiled', '$path.browser_test.dart.js');
      var test = await runTest([
        '-p',
        'chrome',
        '--precompiled=precompiled',
        path,
      ]);
      expect(
        test.stdout,
        containsInOrder([
          'Failed to load script at ',
          'Check that your build generated "$output".',
        ]),
      );
      await test.shouldExit(1);
    });

    test('does not suggest the default script for a custom link', () async {
      await d.file('custom.dart', 'void main() {}').create();
      await d.file('precompiled/custom.html', '''
        <link rel="x-dart-test" href="custom.dart.browser_test.dart.js/other.dart">
        <script src="packages/test/dart.js"></script>
      ''').create();
      var test = await runTest([
        '-p',
        'chrome',
        '--precompiled=precompiled/',
        'custom.dart',
      ]);
      var output = await test.stdout.rest.join('\n');
      expect(output, contains('other.dart.browser_test.dart.js'));
      expect(output, isNot(contains('Check that your build generated')));
      await test.shouldExit(1);
    });

    test('can use the json reporter', () async {
      var test = await runTest([
        '-p',
        'chrome',
        '--precompiled=precompiled/',
        'test.dart',
        '-r',
        'json',
      ]);
      expect(
        test.stdout,
        containsInOrder([
          '{"testID":3,"result":"success"',
          '{"success":true,"type":"done"',
        ]),
      );
      await test.shouldExit(0);
    });

    test('follows symlinks in the precompiled directory', () async {
      // Mimics the merged output directory created by `build_runner test`,
      // where each file is a symlink to a file elsewhere on disk.
      for (var file in ['test.html', 'test.dart.browser_test.dart.js']) {
        Link(
          p.join(d.sandbox, 'linked_precompiled', file),
        ).createSync(p.join(d.sandbox, 'precompiled', file), recursive: true);
      }
      var test = await runTest([
        '-p',
        'chrome',
        '--precompiled=linked_precompiled/',
        'test.dart',
      ]);
      expect(
        test.stdout,
        containsInOrder(['+0: success', '+1: All tests passed!']),
      );
      await test.shouldExit(0);
    });
  }, tags: const ['chrome']);

  group('node tests', () {
    setUp(() async {
      await d.dir('test', [
        d.file('test.dart', '''
          import "package:test/src/bootstrap/node.dart";
          import "package:test/test.dart";

          void main() {
            internalBootstrapNodeTest(() => () => test("success", () {
              expect(true, isTrue);
            }));
          }'''),
      ]).create();
      await _writePackagesFile();

      var jsPath = p.join(d.sandbox, 'test', 'test.dart.node_test.dart.js');
      var dart2js = await TestProcess.start(Platform.resolvedExecutable, [
        'compile',
        'js',
        '--packages=${await Isolate.packageConfig}',
        p.join('test', 'test.dart'),
        '--out=$jsPath',
      ], workingDirectory: d.sandbox);
      await dart2js.shouldExit(0);

      var jsFile = File(jsPath);
      await jsFile.writeAsString(nodePreamble + await jsFile.readAsString());

      await d.dir('test', [
        d.file('test.dart', 'void main() {invalid dart}'),
      ]).create();
    });

    test(
      'run a precompiled version of a test rather than recompiling',
      () async {
        var test = await runTest([
          '-p',
          'node',
          '--precompiled',
          d.sandbox,
          p.join('test', 'test.dart'),
        ]);
        expect(
          test.stdout,
          containsInOrder(['+0: success', '+1: All tests passed!']),
        );
        await test.shouldExit(0);
      },
    );

    test('can use the json reporter', () async {
      var test = await runTest([
        '-p',
        'node',
        '--precompiled',
        d.sandbox,
        p.join('test', 'test.dart'),
        '-r',
        'json',
      ]);
      expect(
        test.stdout,
        containsInOrder([
          '{"testID":3,"result":"success"',
          '{"success":true,"type":"done"',
        ]),
      );
      await test.shouldExit(0);
    });
  }, tags: const ['node']);

  group('vm tests', () {
    setUp(() async {
      await d.dir('test', [
        d.file('test.dart', '''
          import "package:test/test.dart";
          void main() {
            test("true is true", () {
              expect(true, isTrue);
            });
          }
        '''),
        d.file('test.dart.vm_test.dart', '''
          import "dart:isolate";
          import "package:test_core/src/bootstrap/vm.dart";
          import "test.dart" as test;
          void main(_, SendPort message) {
            internalBootstrapVmTest(() => test.main, message);
          }
        '''),
      ]).create();
      await _writePackagesFile();
    });

    test('run in the precompiled directory', () async {
      var test = await runTest([
        '-p',
        'vm',
        '--precompiled=${d.sandbox}',
        'test/test.dart',
      ]);
      expect(
        test.stdout,
        containsInOrder(['+0: true is true', '+1: All tests passed!']),
      );
      await test.shouldExit(0);
    });

    test('can load precompiled dill files if available', () async {
      // Create the snapshot in the sandbox directory.
      var snapshotProcess = await runDart([
        '--snapshot_kind=script',
        '--snapshot=test/test.dart.vm_test.vm.app.dill',
        'test/test.dart.vm_test.dart',
      ]);
      await snapshotProcess.shouldExit(0);

      // Modify the original test so it would fail if it actually got ran, this
      // makes sure the test fails if the dill file isn't loaded.
      var testFile = File(p.join(d.sandbox, 'test', 'test.dart'));
      expect(await testFile.exists(), isTrue);
      var originalContent = await testFile.readAsString();
      await testFile.writeAsString(
        originalContent.replaceAll('isTrue', 'isFalse'),
      );

      // Actually invoke the test with the dill file.
      var testProcess = await runTest([
        '-p',
        'vm',
        '--precompiled=${d.sandbox}',
        'test/test.dart',
      ]);
      expect(
        testProcess.stdout,
        containsInOrder(['+0: true is true', '+1: All tests passed!']),
      );
      await testProcess.shouldExit(0);
    });

    test('can use the json reporter', () async {
      var test = await runTest([
        '-p',
        'vm',
        '--precompiled=${d.sandbox}',
        'test/test.dart',
        '-r',
        'json',
      ]);
      expect(
        test.stdout,
        containsInOrder([
          '{"testID":3,"result":"success"',
          '{"success":true,"type":"done"',
        ]),
      );
      await test.shouldExit(0);
    });
  });
}

Future<void> _writePackagesFile() async {
  var config = (await findPackageConfig(Directory.current))!;
  await d.dir('.dart_tool').create();
  await savePackageConfig(config, Directory(d.sandbox));
}

Future<void> _precompileBrowserTest(String testPath) async {
  var tmpDir = await Directory.systemTemp.createTemp('browser_test');
  var file = File.fromUri(tmpDir.uri.resolve('precompiled.dart'));
  await file.writeAsString('''
        import "package:test/bootstrap/browser.dart";
        import "package:test/test.dart";

        main(_) {
          internalBootstrapBrowserTest(() => () => test("success", () {}));
        }
      ''');

  await d.dir('precompiled', [
    d.file(p.setExtension(testPath, 'html'), '''
          <!DOCTYPE html>
          <html>
          <head>
            <title>test Test</title>
            <script src="$testPath.browser_test.dart.js"></script>
          </head>
          </html>
        '''),
  ]).create();

  var dart2js = await TestProcess.start(Platform.resolvedExecutable, [
    'compile',
    'js',
    '--packages=${(await Isolate.packageConfig)!.toFilePath()}',
    file.path,
    '--out=precompiled/$testPath.browser_test.dart.js',
  ], workingDirectory: d.sandbox);
  await dart2js.shouldExit(0);

  await d.file(testPath, 'void main() {invalid dart}').create();
}
