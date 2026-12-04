// Copyright (c) 2016, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'package:async/async.dart';
import 'package:coverage/coverage.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:stream_channel/isolate_channel.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test_api/backend.dart';
import 'package:vm_service/vm_service.dart' hide Isolate, Version;
import 'package:vm_service/vm_service_io.dart';

import '../../runner/configuration.dart';
import '../../runner/environment.dart';
import '../../runner/load_exception.dart';
import '../../runner/platform.dart';
import '../../runner/plugin/platform_helpers.dart';
import '../../runner/plugin/shared_platform_helpers.dart';
import '../../runner/runner_suite.dart';
import '../../runner/suite.dart';
import '../../util/dart.dart';
import '../../util/io.dart';
import '../../util/package_config.dart';
import '../package_version.dart';
import 'environment.dart';
import 'test_compiler.dart';

var _shouldPauseAfterTests = false;

final bool _supportsCliCompilerAsserts = () {
  var current = Version.parse(Platform.version.split(' ').first);
  return current > Version.parse('3.14.0-107.0.dev');
}();

/// A platform that loads tests in isolates spawned within this Dart process.
class VMPlatform extends PlatformPlugin {
  /// The test runner configuration.
  final _config = Configuration.current;
  final _compiler = TestCompiler(
    p.join(p.current, '.dart_tool', 'test', 'incremental_kernel'),
  );
  final _closeMemo = AsyncMemoizer<void>();
  final _tempDir = createTempDirectory('vm.');

  /// Cleanup work which was started without waiting for it, so that it does
  /// not delay the suite it belongs to.
  ///
  /// Each future removes itself once it completes. Any still pending are
  /// awaited in [close].
  final _pendingCleanups = <Future<void>>{};

  /// Errors from the cleanup in [_pendingCleanups], all reported by [close].
  final _cleanupErrors = <AsyncError>[];

  /// Test processes which have been started and have not yet exited.
  ///
  /// Any left when the platform is closed are killed forcefully, so that one
  /// which ignores a request to exit, or which was never asked to because its
  /// suite failed to load, can't keep [close] from completing.
  final _runningProcesses = <Process>{};

  @override
  Future<RunnerSuite?> load(
    String path,
    SuitePlatform platform,
    SuiteConfiguration suiteConfig,
    Map<String, Object?> message,
  ) async {
    assert(platform.runtime == Runtime.vm);

    _setupPauseAfterTests();

    // Cleanup for everything acquired for this suite, registered as each
    // resource is acquired. Run once the suite is done, or as soon as it fails
    // to load.
    var cleanupCallbacks = <FutureOr<void> Function()>[];
    RunnerSuite? suite;
    try {
      suite = await _loadSuite(
        path,
        platform,
        suiteConfig,
        message,
        cleanupCallbacks,
      );
    } catch (_) {
      _runCleanupCallbacks(cleanupCallbacks);
      if (_closeMemo.hasRun) return null;
      rethrow;
    }
    if (suite == null) _runCleanupCallbacks(cleanupCallbacks);
    return suite;
  }

  /// Loads the suite at [path], adding cleanup for anything it acquires to
  /// [cleanupCallbacks].
  ///
  /// Returns `null` if the platform was closed while loading.
  Future<RunnerSuite?> _loadSuite(
    String path,
    SuitePlatform platform,
    SuiteConfiguration suiteConfig,
    Map<String, Object?> message,
    List<FutureOr<void> Function()> cleanupCallbacks,
  ) async {
    MultiChannel outerChannel;
    Isolate? isolate;
    Future<Never>? exitedBeforeConnecting;
    if (platform.compiler == Compiler.exe ||
        platform.compiler == Compiler.cli) {
      // Everything compiled for this suite goes in a directory of its own so
      // that it can all be deleted as soon as the test process has exited.
      var dir = createTempDirectory('exec.');
      // Replaced by deleting on exit once the test process has started.
      var deleteDir = dir.tryDeleteWithRetry;
      cleanupCallbacks.add(deleteDir);
      var (executable, arguments) = await _compileExecutable(
        platform,
        path,
        suiteConfig.metadata,
        dir,
      );
      if (_closeMemo.hasRun) return null;
      var socketPath = p.join(dir.path, 'socket.sock');
      var serverSocket = await ServerSocket.bind(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
      cleanupCallbacks.add(serverSocket.close);
      var process = await Process.start(
        executable,
        [...arguments, socketPath],
        environment: _environmentFor(platform),
        mode: ProcessStartMode.inheritStdio,
      );
      // The executable can't be deleted while it is still running, so wait for
      // the process to exit first. This starts now rather than when the suite
      // is done so that the directory is also deleted if the process exits
      // before the suite finishes loading.
      cleanupCallbacks
        ..remove(deleteDir)
        ..add(process.kill);
      _trackCleanup(_deleteOnExit(process, dir));
      if (_closeMemo.hasRun) {
        // The platform may have finished closing before the process was
        // tracked, in which case nothing else will kill it.
        process.kill(.sigkill);
        return null;
      }

      // Waiting for a connection alone would never finish if the process
      // exits without connecting, for instance if it crashes on startup or is
      // killed because the platform is closing.
      var socket = await Future.any([
        serverSocket.fastFirst,
        process.exitCode.then(
          (exitCode) => throw LoadException(
            path,
            'The test process exited with code $exitCode before connecting '
            'to the test runner.',
          ),
        ),
      ]);
      cleanupCallbacks.add(socket.destroy);
      outerChannel = MultiChannel<Object?>(jsonSocketStreamChannel(socket));
    } else {
      var receivePort = ReceivePort();
      cleanupCallbacks.add(receivePort.close);
      var exitPort = ReceivePort();
      cleanupCallbacks.add(exitPort.close);
      isolate = await _spawnIsolate(
        path,
        receivePort.sendPort,
        exitPort.sendPort,
        suiteConfig.metadata,
        platform.compiler,
        cleanupCallbacks,
      );
      outerChannel = MultiChannel(IsolateChannel.connectReceive(receivePort));
      // Unlike a socket, the isolate channel doesn't close when the isolate
      // exits, so loading would never finish if the isolate exits first.
      // Closing the port ends the channel once it has delivered any messages
      // the isolate sent before exiting, so an error it reported is still the
      // one that fails the load. Before connecting, the channel doesn't end
      // when the port closes, so that wait races the exit instead. The port
      // holds the exit message until it is listened to.
      var exited = Completer<Never>();
      exitPort.listen((_) {
        receivePort.close();
        exited.completeError(
          LoadException(
            path,
            'The test isolate exited before connecting to the test runner.',
          ),
        );
      });
      exitedBeforeConnecting = exited.future;
      // Request that the isolate is killed before running any callback
      // registered while compiling, so it is less likely to still be using the
      // compilation artifacts when they are deleted. Killing is asynchronous,
      // so this is best effort; anything that can't be deleted yet is left for
      // the temp directory cleanup.
      cleanupCallbacks.insert(0, isolate.kill);
    }
    cleanupCallbacks.add(outerChannel.sink.close);

    VmService? client;
    StreamSubscription<Event>? eventSub;
    // Typical test interaction will go across `channel`, `outerChannel` adds
    // additional communication directly between the test bootstrapping and this
    // platform to enable pausing after tests for debugging.
    var outerQueue = StreamQueue(outerChannel.stream);
    var channelId =
        (await Future.any([outerQueue.next, ?exitedBeforeConnecting])) as int;
    var channel = outerChannel
        .virtualChannel(channelId)
        .transformStream(
          StreamTransformer.fromHandlers(
            handleDone: (sink) async {
              try {
                if (_shouldPauseAfterTests) {
                  outerChannel.sink.add('debug');
                  await outerQueue.next;
                }
              } finally {
                // Always close the sink, even if waiting for the debugger
                // failed, otherwise the suite never completes.
                _runCleanupCallbacks(cleanupCallbacks);
                unawaited(eventSub?.cancel());
                unawaited(client?.dispose());
                sink.close();
              }
            },
          ),
        );

    Environment? environment;
    IsolateRef? isolateRef;
    String? isolateID;
    Uri? serverUri;
    if (_config.debug) {
      if (platform.compiler == Compiler.exe ||
          platform.compiler == Compiler.cli) {
        throw UnsupportedError(
          'Unable to debug tests compiled to `${platform.compiler.identifier}` '
          '(tried to debug $path with the `${platform.compiler.identifier}` compiler).',
        );
      }
      var info = await Service.controlWebServer(
        enable: true,
        silenceOutput: true,
      );
      serverUri = info.serverUri!;
      isolateID = Service.getIsolateId(isolate!)!;

      var serviceWebsocket = _wsUriFor(serverUri);
      client = await vmServiceConnectUri(serviceWebsocket.toString());
      var isolateNumber = int.parse(isolateID.split('/').last);
      isolateRef = (await client.getVM()).isolates!.firstWhere(
        (isolate) => isolate.number == isolateNumber.toString(),
      );
      await client.setName(isolateRef.id!, path);
      var url = _devtoolsUriFor(serviceWebsocket);
      environment = VMEnvironment(url, isolateRef, client);
    }

    environment ??= const PluginEnvironment();

    var controller = deserializeSuite(
      path,
      platform,
      suiteConfig,
      environment,
      channel.cast(),
      message,
      gatherCoverage: () {
        if (serverUri == null || isolateID == null) {
          throw StateError(
            'VM Service is not running, cannot gather coverage.',
          );
        }
        return _gatherCoverage(serverUri, isolateID, _config);
      },
    );

    if (isolateRef != null) {
      await client!.streamListen('Debug');
      eventSub = client.onDebugEvent.listen((event) {
        if (event.kind == EventKind.kResume) {
          controller.setDebugging(false);
        } else if (event.kind == EventKind.kPauseInterrupted ||
            event.kind == EventKind.kPauseBreakpoint ||
            event.kind == EventKind.kPauseException) {
          controller.setDebugging(true);
        }
      });
    }

    return await controller.suite;
  }

  @override
  Future close() => _closeMemo.runOnce(() async {
    // Suites which are still finishing can start more cleanup while this
    // waits, so keep going until there is none left.
    // The Futures in `_pendingCleanups` remove themselves when completed.
    while (_pendingCleanups.isNotEmpty) {
      for (var process in _runningProcesses) {
        process.kill(.sigkill);
      }
      await [..._pendingCleanups].wait;
    }
    _trackCleanup(_compiler.dispose());
    _trackCleanup(_tempDir.deleteWithRetry());
    await [..._pendingCleanups].wait;

    for (var AsyncError(:error, :stackTrace) in _cleanupErrors) {
      warn('Failed to clean up after VM tests: $error');
      stderr.writeln(stackTrace);
    }
  });

  /// Invokes and removes each callback in [cleanupCallbacks].
  ///
  /// Callbacks are invoked in the order they were added, and cleared so that
  /// they are never invoked more than once. Callbacks are not awaited, so that
  /// a slow cleanup can't delay the suite; instead they are tracked so that
  /// [close] waits for them.
  void _runCleanupCallbacks(List<FutureOr<void> Function()> cleanupCallbacks) {
    cleanupCallbacks
      // `Future.sync` to guard against synchronous errors.
      ..map(Future.sync).forEach(_trackCleanup)
      ..clear();
  }

  /// Adds [cleanup] to the cleanup that [close] waits for.
  ///
  /// It is removed again once it completes. If it fails, the error is recorded
  /// in [_cleanupErrors] to be reported by [close].
  void _trackCleanup(Future<void> cleanup) {
    late final Future<void> tracked;
    tracked = cleanup
        .onError<Object>((error, stackTrace) {
          _cleanupErrors.add(AsyncError(error, stackTrace));
        })
        .whenComplete(() => _pendingCleanups.remove(tracked));
    _pendingCleanups.add(tracked);
  }

  /// Deletes [entity] once [process] has exited.
  ///
  /// The [process] is tracked in [_runningProcesses] until it exits, so that
  /// [close] can kill it if it is still running.
  Future<void> _deleteOnExit(Process process, FileSystemEntity entity) async {
    _runningProcesses.add(process);
    try {
      await process.exitCode;
    } finally {
      _runningProcesses.remove(process);
    }
    await entity.tryDeleteWithRetry();
  }

  String _aotRuntimeFor(SuitePlatform platform) {
    final sanSuffix = switch (platform.runtime) {
      Runtime.vmAsan => '_asan',
      Runtime.vmMsan => '_msan',
      Runtime.vmTsan => '_tsan',
      _ => '',
    };
    final exeSuffix = Platform.isWindows ? '.exe' : '';
    return p.join(
      p.dirname(Platform.resolvedExecutable),
      'dartaotruntime$sanSuffix$exeSuffix',
    );
  }

  Map<String, String> _environmentFor(SuitePlatform platform) {
    // The sanitizers have inconsistent default options, so provide some
    // better defaults if our caller hasn't provided any. SIGABRT=6
    final envKey = switch (platform.runtime) {
      Runtime.vmAsan => 'ASAN_OPTIONS',
      Runtime.vmMsan => 'MSAN_OPTIONS',
      Runtime.vmTsan => 'TSAN_OPTIONS',
      _ => null,
    };
    return envKey == null || Platform.environment.containsKey(envKey)
        ? const {}
        : {envKey: 'halt_on_error=1:exitcode=6:symbolize=1'};
  }

  /// Compiles [path] to an executable or AOT snapshot for [platform].
  ///
  /// All compilation output is written under [outputDir].
  ///
  /// Returns a record of the executable to invoke and the initial arguments
  /// before any additional arguments (such as the socket path).
  Future<(String, List<String>)> _compileExecutable(
    SuitePlatform platform,
    String path,
    Metadata suiteMetadata,
    Directory outputDir,
  ) async {
    if (_config.suiteDefaults.precompiledPath != null) {
      throw UnsupportedError(
        'Precompiled native executable tests are not supported at this time',
      );
    }

    switch (platform.compiler) {
      case Compiler.cli:
        var executable = await _compileToCli(
          platform,
          path,
          suiteMetadata,
          outputDir,
        );
        return (executable, const <String>[]);
      case Compiler.exe:
        var sharedLibrary = await _compileToNative(
          platform,
          path,
          suiteMetadata,
          outputDir,
        );
        return (_aotRuntimeFor(platform), [sharedLibrary]);
      default:
        throw StateError(
          'Unsupported compiler ${platform.compiler} for spawning an executable',
        );
    }
  }

  /// Compiles [path] to a native CLI bundle in [outputDir] using
  /// `dart build cli`.
  Future<String> _compileToCli(
    SuitePlatform platform,
    String path,
    Metadata suiteMetadata,
    Directory outputDir,
  ) async {
    var bootstrapPath = await _bootstrapNativeTestFile(
      path,
      suiteMetadata.languageVersionComment ??
          await rootPackageLanguageVersionComment,
    );

    var buildDir = p.join(outputDir.path, 'cli_build');
    // Find the package the test belongs to. If the test is outside the package
    // config, fall back to workspace root (might be a workspace or a package). In
    // this case no hooks are run.
    final rootPackage =
        (await packageOf(path))?.name ?? (await workspaceRoot).name;
    var processResult = await Process.run(Platform.resolvedExecutable, [
      for (var experiment in enabledExperiments)
        '--enable-experiment=$experiment',
      'build',
      'cli',
      '--target',
      bootstrapPath,
      '--output',
      buildDir,
      '--packages',
      (await packageConfigUri).toFilePath(),
      '--root-package',
      rootPackage,
      if (platform.runtime == Runtime.vmAsan) '--target-sanitizer=asan',
      if (platform.runtime == Runtime.vmMsan) '--target-sanitizer=msan',
      if (platform.runtime == Runtime.vmTsan) '--target-sanitizer=tsan',
      if (_supportsCliCompilerAsserts) '--enable-asserts',
    ]);
    if (processResult.exitCode != 0) {
      throw LoadException(path, '''
exitCode: ${processResult.exitCode}
stdout: ${processResult.stdout}
stderr: ${processResult.stderr}''');
    }
    var executableSuffix = Platform.isWindows ? '.exe' : '';
    var executablePath = p.join(
      buildDir,
      'bundle',
      'bin',
      '${p.basenameWithoutExtension(bootstrapPath)}$executableSuffix',
    );
    if (!await File(executablePath).exists()) {
      throw LoadException(
        path,
        'Compiled executable not found at $executablePath',
      );
    }
    return executablePath;
  }

  /// Compiles [path] to a native shared library in [outputDir] using
  /// `dart compile aot-snapshot`.
  ///
  /// Preferable to `dart compile exe` because embedded snapshots are invisible
  /// to native profilers and symbolizers. This should eventually be replaced
  /// with something that supports build hooks.
  Future<String> _compileToNative(
    SuitePlatform platform,
    String path,
    Metadata suiteMetadata,
    Directory outputDir,
  ) async {
    var bootstrapPath = await _bootstrapNativeTestFile(
      path,
      suiteMetadata.languageVersionComment ??
          await rootPackageLanguageVersionComment,
    );
    var output = File(
      p.join(outputDir.path, p.setExtension(p.basename(bootstrapPath), '.so')),
    );
    var processResult = await Process.run(Platform.resolvedExecutable, [
      for (var experiment in enabledExperiments)
        '--enable-experiment=$experiment',
      'compile',
      'aot-snapshot',
      bootstrapPath,
      '--output',
      output.path,
      '--packages',
      (await packageConfigUri).toFilePath(),
      if (platform.runtime == Runtime.vmAsan) '--target-sanitizer=asan',
      if (platform.runtime == Runtime.vmMsan) '--target-sanitizer=msan',
      if (platform.runtime == Runtime.vmTsan) '--target-sanitizer=tsan',
      '--enable-asserts',
    ]);
    if (processResult.exitCode != 0 || !(await output.exists())) {
      throw LoadException(path, '''
exitCode: ${processResult.exitCode}
stdout: ${processResult.stdout}
stderr: ${processResult.stderr}''');
    }
    return output.path;
  }

  /// Spawns an isolate with the current configuration and passes it [message].
  ///
  /// This isolate connects an [IsolateChannel] to [message] and sends the
  /// serialized tests over that channel. A message is sent to [onExit] when the
  /// isolate exits.
  ///
  /// Any callbacks added to [cleanupCallbacks] must be invoked once the suite
  /// is done with the isolate.
  Future<Isolate> _spawnIsolate(
    String path,
    SendPort message,
    SendPort onExit,
    Metadata suiteMetadata,
    Compiler compiler,
    List<FutureOr<void> Function()> cleanupCallbacks,
  ) async {
    var precompiledPath = _config.suiteDefaults.precompiledPath;
    if (precompiledPath != null) {
      return await _spawnPrecompiledIsolate(
        path,
        message,
        onExit,
        precompiledPath,
        compiler,
      );
    }
    return await switch (compiler) {
      .kernel => _spawnIsolateWithUri(
        await _compileToKernel(path, suiteMetadata, cleanupCallbacks),
        message,
        onExit,
      ),
      .source => _spawnIsolateWithUri(
        await _bootstrapIsolateTestFile(
          path,
          suiteMetadata.languageVersionComment ??
              await rootPackageLanguageVersionComment,
        ),
        message,
        onExit,
      ),
      _ => throw StateError(
        'Unsupported compiler $compiler for the VM platform',
      ),
    };
  }

  /// Compiles [path] to kernel and returns the uri to the compiled dill.
  ///
  /// Adds a callback to [cleanupCallbacks] which releases the compiled dill.
  /// It must be invoked once the suite is done with it, otherwise the dill is
  /// retained until the whole run is finished.
  Future<Uri> _compileToKernel(
    String path,
    Metadata suiteMetadata,
    List<FutureOr<void> Function()> cleanupCallbacks,
  ) async {
    final response = await _compiler.compile(
      await absoluteUri(path),
      suiteMetadata,
    );
    var kernelOutputUri = response.kernelOutputUri;
    if (kernelOutputUri != null) {
      cleanupCallbacks.add(() => _compiler.release(kernelOutputUri));
    }
    if (kernelOutputUri == null || response.errorCount > 0) {
      throw LoadException(path, response.compilerOutput ?? 'unknown error');
    }
    return absoluteUri(kernelOutputUri.toFilePath());
  }

  /// Runs [uri] in an isolate, passing [message].
  Future<Isolate> _spawnIsolateWithUri(
    Uri uri,
    SendPort message,
    SendPort onExit,
  ) async {
    return await Isolate.spawnUri(
      uri,
      [],
      message,
      packageConfig: await packageConfigUri,
      checked: true,
      onExit: onExit,
      debugName: 'test_suite:$uri',
    );
  }

  Future<Isolate> _spawnPrecompiledIsolate(
    String testPath,
    SendPort message,
    SendPort onExit,
    String precompiledPath,
    Compiler compiler,
  ) async {
    var testUri = await absoluteUri(
      '${p.join(precompiledPath, testPath)}.vm_test.dart',
    );
    testUri = testUri.replace(path: testUri.path.stripDriveLetterLeadingSlash);

    switch (compiler) {
      case Compiler.kernel:
        // Load `.dill` files from their absolute file path.
        var dillUri = (await Isolate.resolvePackageUri(
          testUri.replace(
            path:
                '${testUri.path.substring(0, testUri.path.length - '.dart'.length)}'
                '.vm.app.dill',
          ),
        ))!;
        if (await File.fromUri(dillUri).exists()) {
          testUri = dillUri;
        }
        // TODO: Compile to kernel manually here? Otherwise we aren't compiling
        // with kernel when we technically should be, based on the compiler
        // setting.
        break;
      case Compiler.source:
        // Just leave test uri as is.
        break;
      default:
        throw StateError('Unsupported compiler for the VM platform $compiler.');
    }
    File? packageConfig = File(
      p.join(precompiledPath, '.dart_tool/package_config.json'),
    );
    if (!(await packageConfig.exists())) {
      packageConfig = File(p.join(precompiledPath, '.packages'));
      if (!(await packageConfig.exists())) {
        packageConfig = null;
      }
    }
    return await Isolate.spawnUri(
      testUri,
      [],
      message,
      packageConfig: packageConfig?.uri,
      checked: true,
      onExit: onExit,
      debugName: 'test_suite:$testUri',
    );
  }

  /// Bootstraps the test at [testPath] and writes its contents to a temporary
  /// file.
  ///
  /// Returns the [Uri] to the created file.
  Future<Uri> _bootstrapIsolateTestFile(
    String testPath,
    String languageVersionComment,
  ) async {
    var file = File(
      p.join(
        _tempDir.path,
        p.setExtension(testPath, '.bootstrap.isolate.dart'),
      ),
    );
    if (!file.existsSync()) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(
          testBootstrapContents(
            testUri: await absoluteUri(testPath),
            languageVersionComment: languageVersionComment,
            packageConfigUri: await packageConfigUri,
            testType: VmTestType.isolate,
          ),
        );
    }
    return file.uri;
  }

  /// Bootstraps the test at [testPath] for native execution and writes its
  /// contents to a temporary file.
  ///
  /// Returns the path to the created file.
  Future<String> _bootstrapNativeTestFile(
    String testPath,
    String languageVersionComment,
  ) async {
    var file = File(
      p.join(_tempDir.path, p.setExtension(testPath, '.bootstrap.native.dart')),
    );
    if (!file.existsSync()) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(
          testBootstrapContents(
            testUri: await absoluteUri(testPath),
            languageVersionComment: languageVersionComment,
            packageConfigUri: await packageConfigUri,
            testType: VmTestType.process,
          ),
        );
    }
    return file.path;
  }
}

Future<Map<String, dynamic>> _gatherCoverage(
  Uri serviceUri,
  String isolateId,
  Configuration config,
) async {
  return await collect(
    serviceUri,
    false,
    false,
    false,
    await _filterCoveragePackages(config.coveragePackages, config.coverageLcov),
    isolateIds: {isolateId},
    branchCoverage: config.branchCoverage,
  );
}

Uri _wsUriFor(Uri observatoryUrl) =>
    observatoryUrl.replace(scheme: 'ws').resolve('ws');

Uri _devtoolsUriFor(Uri serviceUri) {
  assert(serviceUri.isScheme('ws'));
  return serviceUri
      .resolve('devtools/debugger')
      .replace(
        scheme: 'http',
        queryParameters: {'uri': '$serviceUri'},
        fragment: '',
      );
}

var _hasRegistered = false;
void _setupPauseAfterTests() {
  if (_hasRegistered) return;
  _hasRegistered = true;
  registerExtension('ext.test.pauseAfterTests', (_, _) async {
    _shouldPauseAfterTests = true;
    return ServiceExtensionResponse.result(jsonEncode({}));
  });
}

Future<Set<String>> _filterCoveragePackages(
  List<RegExp>? coveragePackages,
  String? coverageLcov,
) async {
  if (coverageLcov == null && coveragePackages == null) {
    // If no filters were provided and the JSON workflow is used, report all
    // coverage. This is required to maintain backward compatibility
    // particularly in cases where coverage is required for files outside of the
    // lib directory.
    // See https://github.com/dart-lang/test/issues/2581.
    return {};
  }
  if (coveragePackages == null || coveragePackages.isEmpty) {
    return workspacePackageNames(await workspaceRoot);
  } else {
    return (await currentPackageConfig).packages
        .map((package) => package.name)
        .where((name) => coveragePackages.any((re) => re.hasMatch(name)))
        .toSet();
  }
}

// TODO(https://github.com/dart-lang/sdk/issues/64166) remove along with the
// integration test when the min SDK does not leak sockets to subproceesses.
@visibleForTesting
extension FastFirst<T> on Stream<T> {
  /// Like [first] but does not wait for the Future returned when cancelling the
  /// stream subscription.
  Future<T> get fastFirst {
    final completer = Completer<T>();
    StreamSubscription<T>? subscription;
    var needsCancel = false;
    void cancel() {
      if (subscription case final subscription?) {
        unawaited(subscription.cancel());
      } else {
        needsCancel = true;
      }
    }

    subscription = listen(
      (value) {
        if (completer.isCompleted) return;
        cancel();
        completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (completer.isCompleted) return;
        cancel();
        completer.completeError(error, stackTrace);
      },
      onDone: () {
        if (completer.isCompleted) return;
        completer.completeError(StateError('No element'));
      },
    );
    if (needsCancel) {
      unawaited(subscription.cancel());
    }
    return completer.future;
  }
}


extension <T> on Completer<T> {
  /// Completes [future] with [value] if this completer is not already
  /// completed.
  ///
  /// Returns `true` if this call completed the completer, or `false` if
  /// [isCompleted] was already `true`.
  ///
  /// The completer is marked as completed immediately when this method is
  /// called, even if [value] is a [Future] that has not yet completed. Calling
  /// `completeOnce(someFuture)` followed by `completeOnce(otherValue)` returns
  /// `false` on the second call even if `someFuture` has not completed and no
  /// listeners on [future] have received a value yet.
  bool completeOnce([FutureOr<T>? value]) {
    if (isCompleted) return false;
    complete(value);
    return true;
  }

  /// Completes [future] with [error] and optional [stackTrace] if this
  /// completer is not already completed.
  ///
  /// Returns `true` if this call completed the completer, or `false` if
  /// [isCompleted] was already `true`.
  ///
  /// If this completer was previously completed with a [Future] via [complete]
  /// or [completeOnce], [isCompleted] is immediately `true` and this method
  /// returns `false` even if that future has not yet completed.
  bool completeErrorOnce(Object error, [StackTrace? stackTrace]) {
    if (isCompleted) return false;
    completeError(error, stackTrace);
    return true;
  }
}
