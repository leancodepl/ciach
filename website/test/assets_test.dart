/// Checks that the committed assets in `web/` match what
/// `tool/generate_assets.dart` writes, so that they can't drift from their
/// Dart source. Text files have to be equal. In images, small antialiasing
/// differences are tolerated, but a changed layout, color or font is not.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../tool/generate_assets.dart' show imageAssets, textAssets;
import '../tool/src/asset_renderer.dart';
import 'support/pixel_compare.dart';

/// Share of pixels that may differ before an asset fails.
const maxDifferingShare = 0.005;

void main() {
  late AssetRenderer renderer;

  setUpAll(() async {
    renderer = await .launch();
  });

  tearDownAll(() => renderer.close());

  for (final MapEntry(key: asset, value: content) in textAssets.entries) {
    test(asset, () {
      final file = File(p.join('web', asset));
      expect(
        file.readAsStringSync(),
        content,
        reason:
            '${file.path} differs from its Dart source. If the change is '
            'intended, run `dart run tool/generate_assets.dart` and commit '
            'the result.',
      );
    });
  }

  for (final MapEntry(key: asset, value: render) in imageAssets.entries) {
    test(asset, () async {
      final file = File(p.join('web', asset));
      final actual = await render(renderer);

      final expected = img.decodeNamedImage(asset, file.readAsBytesSync())!;
      final rendered = img.decodeNamedImage(asset, actual)!;
      expect(
        (rendered.width, rendered.height),
        (expected.width, expected.height),
        reason: '${file.path} has a different size than the render',
      );

      final result = compare(expected, rendered);
      final share = result.differing / (expected.width * expected.height);
      if (share > maxDifferingShare) {
        final keep = Directory.systemTemp.createTempSync('ciach-assets-diff-');
        File(p.join(keep.path, p.basename(asset))).writeAsBytesSync(actual);
        File(p.join(keep.path, '${p.basenameWithoutExtension(asset)}.diff.png'))
            .writeAsBytesSync(img.encodePng(result.diff));
        fail(
          '${file.path}: ${result.differing} pixels differ '
          '(${(share * 100).toStringAsFixed(3)}%). The render and a diff are '
          'in ${keep.path}. If the change is intended, run '
          '`dart run tool/generate_assets.dart` and commit the result.',
        );
      }
    });
  }
}
