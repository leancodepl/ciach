/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  test(
    '`generatedWith` finds only the locales of a template with two extensions',
    () {
      final dir = createTempDir()
        ..write('strings.gen.dart', '''
import 'strings_helpers.dart';
import 'strings_en.gen.dart';
import 'strings_pl.gen.dart' deferred as strings_pl;
''');

      check(
        generatedWith(p.join(dir.path, 'strings.gen.dart')).map(p.basename),
      ).deepEquals([
        'strings.gen.dart',
        'strings_en.gen.dart',
        'strings_pl.gen.dart',
      ]);
    },
  );
}
