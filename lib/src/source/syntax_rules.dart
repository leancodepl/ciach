/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/constructor_syntax.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/patterns.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, Range;

/// Structural checks over a declaration or a reference, read from the code
/// and the server's semantic tokens cached in [SourceIndex]. When a check
/// cannot confirm a shape, it answers in the direction that keeps code.
extension StructuralChecks on SourceIndex {
  /// Whether [ctor] is a redirecting factory, `factory X(..) = Target;`. Also
  /// true when its syntax is unknown.
  bool isRedirectingFactory(Candidate ctor) =>
      tokenAt(
        ctor.path,
        ctor.symbol.selectionRange.start,
      )?.let((name) => declarationOf(ctor.path, name).isRedirectingFactory) ??
      true;

  /// Whether [symbol] in [path] is a static member.
  bool isStatic(String path, DocumentSymbol symbol) =>
      semanticTokens(path)
          ?.startingAt(symbol.selectionRange.start)
          ?.modifiers
          .contains('static') ??
      false;

  /// Whether code can use [member] through `dynamic`, which leaves no
  /// reference to it. A static member and a member of an extension or an
  /// extension type are always found by the static type of their receiver.
  bool isUsableThroughDynamic(Candidate member) =>
      !isStatic(member.path, member.symbol) &&
      !const <OutlineKind>{
        .extension,
        .extensionType,
      }.contains(member.containerOutline?.element.kind);

  /// Whether [field] is `external`, as the fields of an FFI struct are: native
  /// code or JavaScript can read it. Also true when its syntax is unknown, so
  /// that a field that may be `external` isn't reported.
  bool isExternalField(Candidate field) =>
      tokenAt(field.path, field.symbol.selectionRange.start)?.let(
        (name) => declarationOf(field.path, name).hasInHeader('external'),
      ) ??
      true;

  /// Whether [ref] is in an annotation, as its name or in its arguments. Also
  /// true when the syntax of its file is unknown.
  bool isInAnnotation(Location ref) =>
      tokenAtRef(ref)?.let(_isInAnnotation) ?? hasUnknownSyntax(ref);

  /// Whether [candidate] is declared in its type's header: a primary
  /// constructor (`class const Point._(…)`) or a declaring parameter
  /// (`var int x`). Removing either alone breaks the type.
  bool isDeclaredInTypeHeader(Candidate candidate) =>
      candidate.containerOutline != null &&
      isNameInTypeHeader(candidate.path, candidate.symbol.selectionRange.start);

  /// The part of the file that can read the parameters of [function]. Those
  /// of a primary constructor are also read in the class body: in field
  /// initializers, and in its own `this` body.
  Range parameterScopeOf(Candidate function) =>
      (function.symbol.kind == .constructor && isDeclaredInTypeHeader(function)
          ? function.containerOutline?.codeRange
          : null) ??
      function.outline.codeRange;

  /// Whether the declaration named at [position] in [path] is in the header of
  /// the type that declares it rather than in its body. Also true when its
  /// syntax is unknown.
  bool isNameInTypeHeader(String path, Position position) =>
      tokenAt(path, position)?.let(isInTypeHeader) ?? true;

  /// Whether [classCandidate] declares at least one `final` *instance* field
  /// (not `static`). Such a field relies on a constructor to be initialized, so
  /// removing the class's sole constructor would strand it
  /// (`final_not_initialized`).
  bool classHasFinalInstanceField(Candidate classCandidate) => _instanceFields(
    classCandidate.path,
    classCandidate.outline,
  ).any((field) => field.modifiers.contains('final'));

  /// Returns the instance fields of [type] in [path] that have no value until a
  /// constructor sets them, or that start as `null`: those without an
  /// initializer that aren't `late`, `external` or `abstract`.
  Iterable<({Outline field, bool isFinal})> fieldsWithoutValue(
    String path,
    Outline type,
  ) => [
    for (final (:field, :modifiers) in _instanceFields(path, type))
      if (field.codeRange.end == field.element.range?.end &&
          modifiers.none(const {'late', 'external', 'abstract'}.contains))
        (field: field, isFinal: modifiers.contains('final')),
  ];

  /// Returns the instance fields of [type] in [path], each with the keywords
  /// that its statement starts with, such as `late` and `final`.
  ///
  /// Only the first declarator's outline range includes the statement's
  /// modifiers (`b` in `final int a, b;` starts at its name), so the modifiers
  /// are read from that range. A field counts as `final` when its tokens are
  /// unknown, so that ciach keeps the constructor that sets it.
  Iterable<({Outline field, Set<String> modifiers})> _instanceFields(
    String path,
    Outline type,
  ) sync* {
    var modifiers = const <String>{};
    for (final member in type.children) {
      if (member.element.kind != .field) {
        continue;
      }
      if (member.hasLeadingMetadata) {
        final tokens = leadingMetadata(path, member);
        modifiers = tokens.isEmpty
            ? const {'final'}
            : {
                for (final token in tokens)
                  if (token.isKeyword) token.text,
              };
      }
      if (!modifiers.contains('static')) {
        yield (field: member, modifiers: modifiers);
      }
    }
  }

  /// Whether [constructor] in [path] is a `factory`. Also true when the tokens
  /// of [path] are unknown, so that ciach doesn't count on it to set fields.
  bool isFactory(String path, Outline constructor) {
    final start = constructor.codeRange.start;
    // `factory() => …` has the keyword in place of a name.
    final end = constructor.element.range?.end ?? constructor.codeRange.end;
    final tokens = semanticTokens(path)?.between(start, end);
    return tokens == null ||
        tokens.isEmpty ||
        tokens.any((token) => token.isKeywordNamed('factory'));
  }

  /// Whether [enumCandidate] uses a bare `values` inside its body, as in
  /// `values.any(…)`. A references query on the enum does not see that use;
  /// [isDotValuesRef] covers the qualified form. Also true when the syntax is
  /// unknown.
  bool enumIteratesOwnValues(Candidate enumCandidate) {
    final path = enumCandidate.path;
    final range = enumCandidate.outline.codeRange;
    bool isMemberOfValue(SemanticToken name) =>
        tokenAt(
          path,
          name.start,
        )?.previous?.isAny(const {'.', '?.', '..', '?..'}) ??
        false;
    final values = semanticTokens(path)
        ?.between(range.start, range.end)
        .where((t) => t.type == 'property' && t.text == 'values');
    return !(values?.every(isMemberOfValue) ?? true);
  }

  /// Whether reference [loc] is an enum name followed by `.values`. Also true
  /// when the syntax of its file is unknown. [enumIteratesOwnValues] covers the
  /// bare form.
  bool isDotValuesRef(Location loc) => switch (tokenAtRef(loc)) {
    null => hasUnknownSyntax(loc),
    Token(next: Token(lexeme: '.', next: Token(lexeme: 'values'))) => true,
    _ => false,
  };

  /// Whether reference [loc] to a class names the superclass of a mixin
  /// application class, as `A` does in `class B = A with M;`. Also true when
  /// the syntax of its file is unknown.
  bool isMixinApplicationSuperclass(Location loc) {
    final name = tokenAtRef(loc);
    if (name == null) {
      return hasUnknownSyntax(loc);
    }
    return name.opener == null &&
        classAliasesIn([
          declarationOf(SourceIndex.pathOf(loc.uri), name),
        ]).any((alias) => alias.isClass && alias.superclass == name);
  }

  /// Whether [loc] names the only type argument of the superclass
  /// [superclass], as `Foo` does in `extends State<Foo>` for `State`.
  bool isOnlyTypeArgumentOfSuperclass(Location loc, String superclass) {
    final name = tokenAtRef(loc);
    if (name == null || name.opener != null) {
      return false;
    }
    final type = declarationOf(SourceIndex.pathOf(loc.uri), name).clauses
        .firstWhereOrNull((clause) => clause.keyword.lexeme == 'extends')
        ?.types
        .first
        .first
        .let(typeNameOf);
    final open = type?.next;
    final arguments = open?.lexeme == '<'
        ? splitAtCommas(open!.inside, end: open.partner).toList()
        : const <TokenRange>[];
    return type?.lexeme == superclass &&
        arguments.length == 1 &&
        typeNameOf(arguments.single.first) == name;
  }

  /// Whether reference [loc] to a class is a type pattern rather than a use:
  /// the type that heads all of the pattern of a `case` or of an arm of a
  /// `switch` expression, as in `Circle()` and `Circle c`. Anything else, such
  /// as a pattern inside another one, or an unknown syntax, is a use.
  bool isPatternRef(Location loc) {
    final name = tokenAtRef(loc);
    if (name == null || !startsPattern(name)) {
      return false;
    }
    final afterType = name.next?.afterTypeArguments;
    final end = switch (afterType) {
      Token(lexeme: '(', :final partner?) => partner.next,
      Token(lexeme: '?', next: Token(isWord: true, :final next)) => next,
      Token(isWord: true, :final next)
          when !afterType.isAny(const {'when', 'as'}) =>
        next,
      _ => null,
    };
    return end?.isAny(const {'=>', ':', 'when', ')'}) ?? false;
  }
}

/// Whether [token] is in an annotation: after its `@`, in its type arguments or
/// in its arguments.
bool _isInAnnotation(Token token) {
  for (Token? part = token; part != null; part = part.opener) {
    final start = part.previousSiblings.firstWhereOrNull(
      (token) => token.lexeme == '@',
    );
    if (start != null && afterMetadata(start).offset > part.offset) {
      return true;
    }
  }
  return false;
}
