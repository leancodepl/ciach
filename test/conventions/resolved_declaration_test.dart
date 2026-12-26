/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:test/scaffolding.dart';

import '../support/declarations.dart';

void main() {
  test('the keywords are those after the last annotation, before the name', () {
    // `@Meta(const []) final int x;`, whose code starts at `x`.
    final declaration = ResolvedDeclaration(
      relativePath: 'lib/a.dart',
      symbol: symbol('x', kind: .variable),
      leadingMetadata: [
        token('annotation', '@'),
        token('class', 'Meta'),
        token('annotation', '('),
        token('keyword', 'const'),
        token('annotation', ')'),
        token('keyword', 'final'),
        token('class', 'int'),
      ],
    );
    // `/// Doc.` and `abstract class Api`, whose code starts at `abstract`.
    final type = ResolvedDeclaration(
      relativePath: 'lib/a.dart',
      symbol: symbol('Api', kind: .class$),
      leadingMetadata: [token('comment', '/// Doc.')],
      tokensBeforeName: [
        token('keyword', 'abstract'),
        token('keyword', 'class'),
      ],
    );

    check(declaration.keywords).deepEquals({'final'});
    check(type.keywords).deepEquals({'abstract', 'class'});
  });
}
