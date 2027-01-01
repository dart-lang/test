// Copyright (c) 2027, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:test_api/backend.dart' show RemoteException, Suite;

import '../util/package_config.dart';

// A precompiled runner may have no isolate package configuration, or the
// suite may be in a different workspace. Search from the suite once in that
// case, without keeping its configuration alive after the suite is unloaded.
final _configs = Expando<Future<PackageConfig?>>();

Future<PackageConfig?> _configFor(File entrypoint) async {
  final config = await Isolate.packageConfig == null
      ? null
      : await currentPackageConfig;
  if (config?.packageOf(entrypoint.uri) != null) return config;
  return await findPackageConfig(entrypoint.parent) ?? config;
}

/// Sends the contents of [url] to the requesting test over its own channel.
Future<void> sendPackageFile(
  String url,
  Suite suite,
  StreamSink<Object?> sink,
) async {
  try {
    final bytes = await _read(Uri.parse(url), suite);
    // Platform plugins only guarantee transport of JSON-serializable values.
    sink.add({
      'type': 'data',
      'data': bytes == null ? null : base64Encode(bytes),
    });
  } catch (error, stackTrace) {
    sink.add({
      'type': 'error',
      'error': RemoteException.serialize(error, stackTrace),
    });
  } finally {
    await sink.close();
  }
}

Future<Uint8List?> _read(Uri uri, Suite suite) async {
  Never invalid(String message) =>
      throw ArgumentError.value(uri.toString(), 'uri', message);

  if (uri.hasAuthority ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.path.isEmpty ||
      (uri.hasScheme && !uri.isScheme('package'))) {
    invalid('Expected a path or package URI');
  }

  final suitePath = suite.path;
  if (suitePath == null) throw StateError('The test suite path is unknown.');
  final entrypoint = File(suitePath).absolute;
  final config = await (_configs[suite] ??= _configFor(entrypoint));
  final Uri root;
  final Uri resolved;
  if (uri.isScheme('package')) {
    final target = config?.resolve(uri);
    if (target == null) {
      invalid('Could not resolve the package URI');
    }
    root = config![uri.pathSegments.first]!.packageUriRoot;
    resolved = target;
  } else {
    root =
        config?.packageOf(entrypoint.uri)?.root ??
        (p.isWithin(p.current, entrypoint.path)
            ? Directory.current.uri
            : entrypoint.parent.uri);
    resolved = uri.hasAbsolutePath
        ? root.resolveUri(Uri(pathSegments: uri.pathSegments))
        : entrypoint.uri.resolveUri(uri);
  }

  // Check both the requested path and the target of any symbolic links.
  void checkPath(String root, String path) {
    if (!p.isWithin(root, path) && !p.equals(root, path)) {
      invalid('File is outside the package');
    }
  }

  final directory = Directory.fromUri(root);
  final file = File.fromUri(resolved);
  checkPath(directory.path, file.path);
  try {
    final path = await file.resolveSymbolicLinks();
    checkPath(await directory.resolveSymbolicLinks(), path);
    if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
      invalid('Expected a regular file');
    }
    return await File(path).readAsBytes();
  } on PathNotFoundException {
    return null;
  }
}
