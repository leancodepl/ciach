/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/flutter_gen_asset.dart';
import 'package:ciach/src/fetch/asset_search.dart';
import 'package:test/scaffolding.dart';

void main() {
  final search = AssetSearch([
    for (final path in [
      'LICENSE',
      'assets/dark/logo.png',
      'assets/flags/de.png',
      'assets/light/logo.png',
      'assets/my sounds/click.mp3',
    ])
      .new(packageRoot: '/app', path: path),
  ]);

  Map<String, List<String>> pathsBy(
    Iterable<FlutterGenAsset> Function(String text) find,
    Iterable<String> texts,
  ) => {
    for (final text in texts)
      text: find(text).map((asset) => asset.path).toSet().toList()..sort(),
  };

  test('`namedIn` finds the assets whose file name is in the text', () {
    const expected = {
      '': <String>[],
      'de': <String>[],
      'e.png': <String>[],
      'de.png': ['assets/flags/de.png'],
      'inside.png, de.pngs': ['assets/flags/de.png'],
      'logo.png': ['assets/dark/logo.png', 'assets/light/logo.png'],
      'the LICENSE of click.mp3': ['LICENSE', 'assets/my sounds/click.mp3'],
    };

    check(pathsBy(search.namedIn, expected.keys)).deepEquals(expected);
  });

  test('`continuing` finds the assets whose path can continue the text', () {
    const inAssets = [
      'assets/dark/logo.png',
      'assets/flags/de.png',
      'assets/light/logo.png',
      'assets/my sounds/click.mp3',
    ];
    const flag = ['assets/flags/de.png'];
    const expected = {
      '': <String>[],
      '/': <String>[],
      'assets': inAssets,
      '/assets': inAssets,
      'packages/app/assets/': inAssets,
      'the assets': <String>[],
      'flags': <String>[],
      'assets/flags': flag,
      'assets/fl': flag,
      'asset:///assets/flags/': flag,
      'assets/flags/x': <String>[],
      'assets/flags/ of a country': <String>[],
      'flags/': flag,
      'flags/d': flag,
      'https://example.com/flags/': <String>[],
      'my sounds/': ['assets/my sounds/click.mp3'],
    };

    check(pathsBy(search.continuing, expected.keys)).deepEquals(expected);
  });

  test('`canNameAsset` needs a directory, an extension or a whole name', () {
    const expected = {
      "print('flags' + x)": true,
      r"print('$x.mp3')": true,
      "print('LICENSE')": true,
      "print('license of a font')": false,
    };

    check({
      for (final source in expected.keys) source: search.canNameAsset(source),
    }).deepEquals(expected);
  });
}
