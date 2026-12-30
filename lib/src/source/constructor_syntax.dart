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

/// The names of a class and of its superclass.
typedef SubclassNames = ({Token subclass, Token superclass});

/// Returns the classes among [declarations] whose primary constructor calls the
/// unnamed constructor of the superclass without `super(…)`, such as
/// `class Sub(super.x) extends Base;`.
Iterable<SubclassNames> implicitSuperCallersIn(
  Iterable<DeclarationTokens> declarations,
) => declarations.map(_implicitSuperCallerOf).nonNulls;

SubclassNames? _implicitSuperCallerOf(DeclarationTokens declaration) {
  // Before `extends`, only a primary constructor has a parameter list.
  final beforeExtends = declaration.header.takeWhile(
    (token) => token.lexeme != 'extends',
  );
  final superclass = declaration.superclassName;
  final subclass = beforeExtends
      .skipWhile((token) => token.lexeme != 'class')
      .skip(1)
      .firstWhereOrNull((token) => token.lexeme != 'const');
  if (superclass == null ||
      subclass == null ||
      beforeExtends.none((token) => token.lexeme == '(')) {
    return null;
  }
  // The other constructors of such a class can't call `super(…)`.
  final callsSuper = DeclarationTokens.from(
    declaration.headerEnd?.inside,
  ).expand(_superCallsIn).isNotEmpty;
  return callsSuper ? null : (subclass: subclass, superclass: superclass);
}

/// The `super` of each `super(…)` and `super.named(…)` in the initializers of
/// [constructor].
Iterable<Token> _superCallsIn(DeclarationTokens constructor) =>
    switch (constructor.headerEnd) {
      Token(lexeme: ':') && final colon =>
        TokenRange(colon, constructor.range.last).tokens.where(
          (token) =>
              token.lexeme == 'super' &&
              token.previous!.isAny(const {':', ','}),
        ),
      _ => const [],
    };

extension ConstructorSyntax on DartTokens {
  /// The names of the superclass constructors that constructors call, such as
  /// `named` in `Sub() : super.named();`.
  Iterable<Token> get superConstructorNames => _declarationsInTypes
      .expand(_superCallsIn)
      .map(
        (token) => switch (token.next) {
          Token(lexeme: '.', next: final name) => name,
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

  /// The declarations in the bodies of types.
  Iterable<DeclarationTokens> get _declarationsInTypes => all
      .where((token) => token.lexeme == '{' && token.opener == null)
      .expand((body) => DeclarationTokens.from(body.inside));
}
