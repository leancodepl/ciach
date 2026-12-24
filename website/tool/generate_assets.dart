/// Writes the generated assets in `web/`: the icons, the social card,
/// `favicon.svg` and the web manifest. Run it from `website/` after a change
/// to the palette, the `Icon.ciach` mark, `webManifest`, the `OgCard` component
/// or the styles that the card uses, and commit the result:
///
///     dart run tool/generate_assets.dart
///
/// The images are rendered in a pinned Chrome for Testing, which is downloaded
/// into `.dart_tool/puppeteer` on the first run.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:ciach_website/components/icons.dart';
import 'package:ciach_website/components/og_card.dart';
import 'package:ciach_website/seo.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'src/asset_renderer.dart';

/// The text files, by their path in `web/`.
final textAssets = <String, String>{
  'favicon.svg': '${faviconSvg()}\n',
  'site.webmanifest': webManifest,
};

/// The images to render, by their path in `web/`. Together with
/// `favicon.svg` they are the icon set browsers, crawlers and home screens
/// look for: a legacy `.ico` at the root, a PNG tab icon for browsers without
/// SVG favicons, the iOS touch icon, and the two manifest sizes.
final imageAssets = <String, Future<Uint8List> Function(AssetRenderer)>{
  // Rounded with transparent corners for browser tabs.
  'favicon.ico': (render) async => img.encodeIco(
    img.decodePng(await render.icon(size: 32, radius: 14, transparent: true))!,
  ),
  'favicon.png': (render) =>
      render.icon(size: 96, radius: 14, transparent: true),
  // Full-bleed for iOS and Android, which mask the corners themselves. The
  // mark sits within the inner 80%, so the manifest icons pass as maskable.
  'apple-touch-icon.png': (render) => render.icon(size: 180, radius: 0),
  'icon-192.png': (render) => render.icon(size: 192, radius: 0),
  'icon-512.png': (render) => render.icon(size: 512, radius: 0),
  'images/og.png': (render) => render.component(
    const OgCard(),
    width: OgCard.width,
    height: OgCard.height,
    fonts: OgCard.fonts,
  ),
};

Future<void> main() async {
  for (final MapEntry(key: asset, value: content) in textAssets.entries) {
    File(p.join('web', asset)).writeAsStringSync(content);
  }
  final renderer = await AssetRenderer.launch();
  try {
    for (final MapEntry(key: asset, value: render) in imageAssets.entries) {
      File(p.join('web', asset)).writeAsBytesSync(await render(renderer));
    }
  } finally {
    await renderer.close();
  }
}
