/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/options.dart';

import 'temp_package.dart';

const _header = '''
// dart format width=80

/// GENERATED CODE - DO NOT MODIFY BY HAND
/// *****************************************************
///  FlutterGen
/// *****************************************************

// coverage:ignore-file
// ignore_for_file: type=lint
''';

/// The start of the class that FlutterGen writes for the images. The real one
/// uses Flutter's widgets.
const _assetGenImage = r'''
class AssetGenImage {
  const AssetGenImage(this._assetName, {this.flavors = const {}});

  final String _assetName;

  final Set<String> flavors;

  String get path => _assetName;

  String get keyName => 'packages/app/$_assetName';
}
''';

/// Runs ciach on [package] as the CLI does.
Future<FinderResult> scanAsCli(
  Directory package, [
  List<String> arguments = const [],
]) => Ciach(
  resolveOptions(
    resolveConfiguration([package.path, ...arguments], const .empty()),
    progressDefault: false,
    detectedCi: null,
  ).finder,
).run();

/// Writes a package whose `lib/gen/assets.gen.dart` is [generated], without
/// its header, with the files in [assets] and the other [files].
Directory writeFlutterGenPackage({
  required String generated,
  required List<String> assets,
  required Map<String, String> files,
}) => writeTempPackage('app', {
  'lib/gen/assets.gen.dart': [_header, generated, _assetGenImage].join('\n'),
  for (final asset in assets) asset: '',
  ...files,
});
