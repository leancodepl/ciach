/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The code that uses a constructor without calling it by the name of its
/// class.
library;

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:collection/collection.dart';

/// A mixin application class, such as `class Mix = Base with M;`, or a type
/// alias, which its superclass can be: its name, and the name of the superclass
/// or of the aliased type.
typedef ClassAlias = ({Token name, bool isClass, Token superclass});

/// Returns the mixin application classes and the aliases of named types among
/// [declarations].
Iterable<ClassAlias> classAliasesIn(Iterable<DeclarationTokens> declarations) =>
    declarations.map(_classAliasOf).nonNulls;

ClassAlias? _classAliasOf(DeclarationTokens declaration) {
  final keyword = declaration.header.firstWhereOrNull(
    (token) => token.isAny(const {'class', 'typedef'}),
  );
  final first = declaration.headerEnd?.lexeme == '='
      ? declaration.headerEnd!.next
      : null;
  if (keyword == null || first == null || !first.isWord) {
    return null;
  }
  final superclass = typeNameOf(first);
  final isClass = keyword.lexeme == 'class';
  final afterType = superclass.next?.afterTypeArguments;
  final end = afterType?.lexeme == '?' ? afterType?.next : afterType;
  return isClass || end?.lexeme == ';'
      ? (name: keyword.next!, isClass: isClass, superclass: superclass)
      : null;
}

extension ConstructorSyntax on DartTokens {
  /// The names of the superclass constructors that constructors call, such as
  /// `named` in `Sub() : super.named();`.
  Iterable<Token> get superConstructorNames => _declarationsInTypes
      .where((declaration) => declaration.headerEnd?.lexeme == ':')
      .expand((declaration) => declaration.headerEnd!.siblings)
      .where((token) => token.isAny(const {':', ','}))
      .map(
        (token) => switch (token.next) {
          Token(lexeme: 'super', next: Token(lexeme: '.', next: final name)) =>
            name,
          _ => null,
        },
      )
      .nonNulls;

  /// The names in the target of each redirecting factory, such as `Circle` and
  /// `named` in `factory Shape() = Circle.named;`.
  Iterable<List<Token>> get redirectionTargets => _declarationsInTypes
      .where((declaration) => declaration.isRedirectingFactory)
      .map(
        (declaration) => between(
          declaration.headerEnd!.end,
          declaration.range.last.offset,
        ).where((token) => token.isWord && token.lexeme != 'new').toList(),
      );

  /// Whether the type named at [offset] is followed by the name of a
  /// constructor, as in `Mix.named` and `Mix<int>.named`.
  bool isConstructorNameAfter(int offset) =>
      at(offset)?.next?.afterTypeArguments?.lexeme == '.';

  /// The declarations in the bodies of types.
  Iterable<DeclarationTokens> get _declarationsInTypes => all
      .where((token) => token.lexeme == '{' && token.opener == null)
      .expand((body) => DeclarationTokens.from(body.inside));
}
