/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// What the entry-point rules read about a declaration: its name and place,
/// the packages that declare its annotations, and the classes of its
/// annotations and supertypes as the analysis server resolves them.
library;

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol, Position;

/// A class as the analysis server resolves it.
final class ResolvedClass {
  const ResolvedClass(this.name, this.package);

  /// The name of the class, without type parameters.
  final String name;

  /// The package that declares the class, such as `flutter`, or `null` for a
  /// class outside every package, such as `Object`.
  final String? package;

  /// Whether this is the class [name] from [package], or from any package
  /// when [package] is `null`.
  bool isNamed(String name, {String? package}) =>
      this.name == name && (package == null || this.package == package);

  @override
  bool operator ==(Object other) =>
      other is ResolvedClass && other.name == name && other.package == package;

  @override
  int get hashCode => Object.hash(name, package);

  @override
  String toString() =>
      package?.let((package) => 'package:$package $name') ?? name;
}

/// The class of the object that an annotation creates, with its supertypes:
/// `Preview` for `@Preview()`, or for `@preview` with
/// `const preview = Preview();`.
final class AnnotationClass {
  const AnnotationClass(this.type, this.supertypes, {this.argument});

  /// The class of the object.
  final ResolvedClass type;

  /// All the supertypes of [type].
  final Set<ResolvedClass> supertypes;

  /// The value of the string literal that the first argument of the
  /// constructor call is: `name` in `@Preview('name')`, and also for
  /// `@preview` with `const preview = Preview('name');`.
  final String? argument;

  static const _supertypesEquality = SetEquality<ResolvedClass>();

  @override
  bool operator ==(Object other) =>
      other is AnnotationClass &&
      other.type == type &&
      other.argument == argument &&
      _supertypesEquality.equals(other.supertypes, supertypes);

  @override
  int get hashCode =>
      Object.hash(type, argument, _supertypesEquality.hash(supertypes));

  @override
  String toString() => [
    '$type',
    if (argument case final argument?) "with '$argument'",
    'supertypes $supertypes',
  ].join(', ');
}

/// A declaration that the entry-point rules are checked against.
final class ResolvedDeclaration {
  const ResolvedDeclaration({
    required this.relativePath,
    required this.symbol,
    this.container,
    this.inEnum = false,
    this.outlineKind = .other,
    this.leadingMetadata = const [],
    this.tokensBeforeName = const [],
    this.annotationPackages = const {},
    this.annotationClasses = const [],
    this.supertypes = const {},
    this.isStruct = false,
  });

  /// The file of the declaration, POSIX and relative to the package root.
  final String relativePath;

  final DocumentSymbol symbol;

  /// The name of the type that declares [symbol], or `null` at the top level.
  final String? container;

  /// The name of the declaration as the report prints it, such as
  /// `Container.member`.
  String get qualifiedName => symbol.qualifiedName(container);

  /// Whether [container] is an enum.
  final bool inEnum;

  /// The kind of the declaration in the analysis server's outline, which,
  /// unlike [symbol], tells a mixin from a class.
  final OutlineKind outlineKind;

  /// The tokens of the declaration's doc comment and annotations.
  final Iterable<SemanticToken> leadingMetadata;

  /// The tokens from the start of the declaration's code to its name, such as
  /// `abstract` and `class` in `abstract class Api`.
  final Iterable<SemanticToken> tokensBeforeName;

  /// The keywords before the name of the declaration, such as `abstract` and
  /// `class` in `abstract class Api`, or `const` in `const int version = 1;`.
  Set<String> get keywords => {
    // A keyword before the last annotation, such as the `const` in
    // `@Meta(const []) final int x;`, belongs to an annotation.
    for (final token in [
      ...leadingMetadata,
      ...tokensBeforeName,
    ].reversed.takeWhile((token) => !token.isAnnotationPunctuation))
      if (token.isKeyword) token.text,
  };

  /// The package that declares each annotation in [leadingMetadata] that a
  /// rule names, by the position of the name after the `@`: `dart:core` for
  /// `pragma` in `@pragma('vm:entry-point')`.
  final Map<Position, String> annotationPackages;

  /// The classes of the objects that the declaration's annotations create.
  final List<AnnotationClass> annotationClasses;

  /// All the supertypes of the declaration when it is a class, and none
  /// otherwise.
  final Set<ResolvedClass> supertypes;

  /// Whether the declaration is a class that extends `Struct` or `Union` from
  /// `dart:ffi`, or that may extend one of them.
  final bool isStruct;
}
