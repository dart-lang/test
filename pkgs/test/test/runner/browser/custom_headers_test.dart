// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/src/runner/browser/compilers/dart2js.dart';
import 'package:test/src/runner/browser/compilers/dart2wasm.dart';
import 'package:test/src/runner/browser/compilers/precompiled.dart';
import 'package:test/test.dart';
import 'package:test_api/backend.dart';
import 'package:test_core/src/runner/configuration.dart';
import 'package:test_core/src/util/exit_codes.dart' as exit_codes;
import 'package:test_core/src/util/package_config.dart';
import 'package:test_descriptor/test_descriptor.dart' as d;

import '../../io.dart';
import '../../utils.dart';

const _sabTestSource = '''
import 'dart:js_interop';
import 'package:test/test.dart';

@JS('crossOriginIsolated')
external bool get crossOriginIsolated;

@JS('SharedArrayBuffer')
extension type SharedArrayBuffer._(JSObject _) implements JSObject {
  external factory SharedArrayBuffer(int length);
  external int get byteLength;
}

void main() {
  test('SharedArrayBuffer is available when cross-origin isolated', () {
    expect(crossOriginIsolated, isTrue);
    expect(SharedArrayBuffer(16).byteLength, 16);
  });
}
''';

void main() {
  setUpAll(precompileTestExecutable);

  group('compiler shelf servers', () {
    late String faviconPath;
    late String defaultTemplatePath;
    late String jsRuntimeWrapper;

    setUpAll(() async {
      var packageConfig = await currentPackageConfig;
      faviconPath = p.fromUri(
        packageConfig.resolve(
          Uri.parse('package:test/src/runner/browser/static/favicon.ico'),
        ),
      );
      defaultTemplatePath = p.fromUri(
        packageConfig.resolve(
          Uri.parse('package:test/src/runner/browser/static/default.html.tpl'),
        ),
      );
      jsRuntimeWrapper = p.fromUri(
        packageConfig.resolve(
          Uri.parse(
            'package:test/src/runner/browser/static/run_wasm_chrome.js',
          ),
        ),
      );
    });

    Future<HttpClientResponse> get(Uri url) async {
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var request = await client.getUrl(url);
      return request.close();
    }

    test('Dart2JsSupport sends custom headers on all HTTP responses', () async {
      var config = configuration(
        customHeaders: {
          'Cross-Origin-Opener-Policy': 'same-origin',
          'Cross-Origin-Embedder-Policy': 'require-corp',
          'X-Test-Header': 'a, b: c',
        },
      );
      var support = await Dart2JsSupport.start(
        config: config,
        defaultTemplatePath: defaultTemplatePath,
        root: d.sandbox,
        faviconPath: faviconPath,
      );
      addTearDown(support.close);

      for (var uri in [
        support.serverUrl.resolve(
          'packages/test/src/runner/browser/static/index.html',
        ),
        support.serverUrl.resolve('foo_test.html'),
        support.serverUrl.resolve('/favicon.ico'),
      ]) {
        var response = await get(uri);
        await response.drain<void>();
        expect(response.statusCode, 200);
        expect(
          response.headers.value('cross-origin-opener-policy'),
          'same-origin',
        );
        expect(
          response.headers.value('cross-origin-embedder-policy'),
          'require-corp',
        );
        expect(response.headers.value('x-test-header'), 'a, b: c');
      }
    });

    test(
      'Dart2WasmSupport sends custom headers on all HTTP responses',
      () async {
        var config = configuration(
          customHeaders: {
            'Cross-Origin-Opener-Policy': 'same-origin',
            'Cross-Origin-Embedder-Policy': 'require-corp',
          },
        );
        var support = await Dart2WasmSupport.start(
          config: config,
          defaultTemplatePath: defaultTemplatePath,
          jsRuntimeWrapper: jsRuntimeWrapper,
          root: d.sandbox,
          faviconPath: faviconPath,
        );
        addTearDown(support.close);

        for (var uri in [
          support.serverUrl.resolve(
            'packages/test/src/runner/browser/static/index.html',
          ),
          support.serverUrl.resolve('foo_test.html'),
          support.serverUrl.resolve('/favicon.ico'),
        ]) {
          var response = await get(uri);
          await response.drain<void>();
          expect(response.statusCode, 200);
          expect(
            response.headers.value('cross-origin-opener-policy'),
            'same-origin',
          );
          expect(
            response.headers.value('cross-origin-embedder-policy'),
            'require-corp',
          );
        }
      },
    );

    test(
      'PrecompiledSupport sends custom headers on all HTTP responses',
      () async {
        var config = configuration(
          customHeaders: {
            'Cross-Origin-Opener-Policy': 'same-origin',
            'Cross-Origin-Embedder-Policy': 'require-corp',
          },
        );
        for (var compiler in [Compiler.dart2js, Compiler.dart2wasm]) {
          var support = await PrecompiledSupport.start(
            compiler: compiler,
            config: config,
            defaultTemplatePath: defaultTemplatePath,
            root: d.sandbox,
            faviconPath: faviconPath,
          );
          addTearDown(support.close);

          for (var uri in [
            support.serverUrl.resolve(
              'packages/test/src/runner/browser/static/index.html',
            ),
            support.serverUrl.resolve('foo_test.html'),
            support.serverUrl.resolve('/favicon.ico'),
          ]) {
            var response = await get(uri);
            await response.drain<void>();
            expect(response.statusCode, 200);
            expect(
              response.headers.value('cross-origin-opener-policy'),
              'same-origin',
            );
            expect(
              response.headers.value('cross-origin-embedder-policy'),
              'require-corp',
            );
          }
        }
      },
    );
  });

  group('CLI --custom-header', () {
    test('parses valid headers including commas and colons', () {
      var config = Configuration.parse([
        '--custom-header',
        'Cross-Origin-Opener-Policy: same-origin',
        '--custom-header',
        'Permissions-Policy: camera=(), geolocation=(self "https://example.com:8443")',
      ]);
      expect(
        config.customHeaders,
        equals({
          'Cross-Origin-Opener-Policy': 'same-origin',
          'Permissions-Policy':
              'camera=(), geolocation=(self "https://example.com:8443")',
        }),
      );
    });

    test('later --custom-header overrides earlier case-insensitively', () {
      var config = Configuration.parse([
        '--custom-header',
        'x-test: first',
        '--custom-header',
        'X-Test: second',
      ]);
      expect(config.customHeaders, equals({'X-Test': 'second'}));
    });

    test('rejects missing colon', () async {
      var test = await runTest(['--custom-header', 'InvalidHeader']);
      expect(
        test.stderr,
        emitsThrough(contains('option must be in the form <name>:<value>')),
      );
      await test.shouldExit(exit_codes.usage);
    });

    test('rejects invalid header name', () async {
      var test = await runTest(['--custom-header', 'Bad Name: value']);
      expect(
        test.stderr,
        emitsThrough(contains('invalid header name "Bad Name"')),
      );
      await test.shouldExit(exit_codes.usage);
    });

    test('rejects header value with newline', () async {
      var test = await runTest(['--custom-header', 'X-Foo: a\nb']);
      expect(test.stderr, emitsThrough(contains('invalid header value')));
      await test.shouldExit(exit_codes.usage);
    });
  });

  group('Chrome SharedArrayBuffer support', () {
    test('is disabled without custom headers', () async {
      await d.file('test.dart', _sabTestSource).create();

      var test = await runTest(['-p', 'chrome', 'test.dart']);
      expect(test.stdout, emitsThrough(contains('-1: Some tests failed.')));
      await test.shouldExit(1);
    }, tags: 'chrome');

    test('works with custom_headers in dart_test.yaml (dart2js)', () async {
      await d
          .file(
            'dart_test.yaml',
            jsonEncode({
              'custom_headers': {
                'Cross-Origin-Opener-Policy': 'same-origin',
                'Cross-Origin-Embedder-Policy': 'require-corp',
              },
            }),
          )
          .create();
      await d.file('test.dart', _sabTestSource).create();

      var test = await runTest(['-p', 'chrome', 'test.dart']);
      expect(test.stdout, emitsThrough(contains('+1: All tests passed!')));
      await test.shouldExit(0);
    }, tags: 'chrome');

    test('works with custom_headers in dart_test.yaml (dart2wasm)', () async {
      await d
          .file(
            'dart_test.yaml',
            jsonEncode({
              'custom_headers': {
                'Cross-Origin-Opener-Policy': 'same-origin',
                'Cross-Origin-Embedder-Policy': 'require-corp',
              },
            }),
          )
          .create();
      await d.file('test.dart', _sabTestSource).create();

      var test = await runTest([
        '-p',
        'chrome',
        '-c',
        'dart2wasm',
        'test.dart',
      ]);
      expect(test.stdout, emitsThrough(contains('+1: All tests passed!')));
      await test.shouldExit(0);
    }, tags: 'chrome');

    test(
      'works with --custom-header CLI flags overriding dart_test.yaml',
      () async {
        await d
            .file(
              'dart_test.yaml',
              jsonEncode({
                'custom_headers': {
                  'cross-origin-opener-policy': 'unsafe-none',
                  'Cross-Origin-Embedder-Policy': 'require-corp',
                },
              }),
            )
            .create();
        await d.file('test.dart', _sabTestSource).create();

        var test = await runTest([
          '-p',
          'chrome',
          '--custom-header',
          'Cross-Origin-Opener-Policy: same-origin',
          'test.dart',
        ]);
        expect(test.stdout, emitsThrough(contains('+1: All tests passed!')));
        await test.shouldExit(0);
      },
      tags: 'chrome',
    );

    test('works with custom_headers in a preset', () async {
      await d
          .file(
            'dart_test.yaml',
            jsonEncode({
              'presets': {
                'sab': {
                  'custom_headers': {
                    'Cross-Origin-Opener-Policy': 'same-origin',
                    'Cross-Origin-Embedder-Policy': 'require-corp',
                  },
                },
              },
            }),
          )
          .create();
      await d.file('test.dart', _sabTestSource).create();

      var test = await runTest(['-p', 'chrome', '-P', 'sab', 'test.dart']);
      expect(test.stdout, emitsThrough(contains('+1: All tests passed!')));
      await test.shouldExit(0);
    }, tags: 'chrome');
  });
}
