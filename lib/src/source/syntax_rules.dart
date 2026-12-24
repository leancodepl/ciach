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
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, Range, SelectionRange;

/// Structural checks over a declaration or a reference, read from the
/// server's semantic tokens and selection ranges cached in [SourceIndex]. When
/// a check cannot confirm a shape, it answers in the direction that keeps code.
extension StructuralChecks on SourceIndex {
  /// Whether [ctor] is a redirecting factory, `factory X(..) = Target;`, which
  /// `ReferenceFetch.findRedirectUses` fetches the syntax for.
  bool isRedirectingFactory(Candidate ctor) =>
      redirectTargetOf(ctor.path, ctor.outline) != null;

  /// The range of `Target` in the redirecting factory [ctor],
  /// `factory X(..) = Target;`, or `null` when [ctor] is anything else.
  ///
  /// Walks outwards from the constructor's last token. In a redirecting
  /// factory that reaches the declaration node directly; in a factory with a
  /// body it hits the body node first, which ends where the declaration ends.
  Range? redirectTargetOf(String path, Outline ctor) {
    final Outline(:range, :codeRange) = ctor;
    final last = lastTokenOfFactory(path, ctor);
    if (last == null) {
      return null;
    }
    var node = selectionRangeAt(path, last);
    var parent = node?.parent;
    while (node != null && parent != null) {
      if (parent.range == range || parent.range == codeRange) {
        return node.range;
      }
      if (parent.range.end == codeRange.end) {
        return null; // a function body, so `=>`/`{` follows the signature
      }
      node = parent;
      parent = node.parent;
    }
    return null;
  }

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
  /// code or JavaScript can read it. Also true when the server sent no syntax
  /// node for its name, so that a field that may be `external` isn't reported.
  bool isExternalField(Candidate field) {
    final path = field.path;
    final name = field.symbol.selectionRange.start;
    var node = selectionRangeAt(path, name);
    if (node == null) {
      return true;
    }
    // The first node that ends with `;` holds the whole declaration.
    while (node != null && textOf(path, node.range)?.endsWith(';') != true) {
      node = node.parent;
    }
    // A declaring parameter has no such node inside its type, and can't be
    // `external`.
    final type = field.containerSymbol?.selectionRange.start;
    if (node == null || (type != null && node.range.start.atOrBefore(type))) {
      return false;
    }
    return hasKeyword(
          'external',
          path: path,
          range: .new(start: node.range.start, end: name),
        ) ??
        true;
  }

  /// Whether [ref] is in an annotation, as its name or in its arguments. Also
  /// true when the selection range at [ref] isn't cached.
  bool isInAnnotation(Location ref) {
    final path = SourceIndex.pathOf(ref.uri);
    final node = selectionRangeAt(path, ref.range.start);
    if (node == null) {
      return true;
    }
    var start = node.range.start;
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      // The node of an annotated declaration starts with `@` too, but the text
      // before the declaration's name or body is more than the annotation's.
      final before = textOf(path, .new(start: parent.range.start, end: start));
      if (before != null && _annotationStart.hasMatch(before)) {
        return true;
      }
      start = parent.range.start;
    }
    return false;
  }

  /// `@` and the start of the annotation's name, or all of it.
  static final _annotationStart = RegExp(r'^@[\w$.]*$');

  /// The last token of [ctor], where [redirectTargetOf] needs a selection
  /// range. `null` unless [ctor] is a `factory`.
  Position? lastTokenOfFactory(String path, Outline ctor) {
    final range = ctor.codeRange;
    return ctor.element.kind == .constructor && isFactory(path, ctor)
        ? semanticTokens(
            path,
          )?.between(range.start, range.end).lastOrNull?.start
        : null;
  }

  /// Whether [candidate] is declared in its type's header: a primary
  /// constructor (`class const Point._(…)`) or a declaring parameter
  /// (`var int x`). Removing either alone breaks the type.
  bool isDeclaredInTypeHeader(Candidate candidate) => isNameInTypeHeader(
    candidate.path,
    candidate.symbol.selectionRange.start,
    candidate.containerOutline,
  );

  /// The part of the file that can read the parameters of [function]. Those
  /// of a primary constructor are also read in the class body: in field
  /// initializers, and in its own `this` body.
  Range parameterScopeOf(Candidate function) =>
      (function.symbol.kind == .constructor && isDeclaredInTypeHeader(function)
          ? function.containerOutline?.codeRange
          : null) ??
      function.outline.codeRange;

  /// Whether the declaration named at [position] in [path] is in [type]'s
  /// header rather than its body.
  ///
  /// Walks outwards from the name to the first node ending where the type
  /// ends: the body for a body member, the type itself for a header
  /// declaration.
  bool isNameInTypeHeader(String path, Position position, Outline? type) {
    if (type == null) {
      return false;
    }
    final end = type.codeRange.end;
    var node = selectionRangeAt(path, position);
    while (node != null && node.range.end != end) {
      node = node.parent;
    }
    return node != null &&
        (node.range == type.codeRange || node.range == type.range);
  }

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
  /// [isDotValuesRef] covers the qualified form. A bare `values` is one whose
  /// enclosing expression starts at the token itself, not at a receiver.
  bool enumIteratesOwnValues(Candidate enumCandidate) =>
      valuesTokensIn(enumCandidate).any((token) {
        final parent = selectionRangeAt(
          enumCandidate.path,
          token.start,
        )?.parent;
        return parent != null && parent.range.start == token.start;
      });

  /// The `values` property tokens inside the body of [enumCandidate].
  Iterable<SemanticToken> valuesTokensIn(Candidate enumCandidate) {
    final range = enumCandidate.outline.codeRange;
    return semanticTokens(enumCandidate.path)
            ?.between(range.start, range.end)
            .where((t) => t.type == 'property' && t.text == 'values') ??
        const [];
  }

  /// Whether reference [loc] is an enum name followed by `.values`: the name
  /// and the `values` token form one expression node. [enumIteratesOwnValues]
  /// covers the bare form.
  bool isDotValuesRef(Location loc) {
    final path = SourceIndex.pathOf(loc.uri);
    final position = loc.range.start;
    final tokens = semanticTokens(path);
    final parent = selectionRangeAt(path, position)?.parent;
    if (tokens == null || parent == null || parent.range.start != position) {
      return false;
    }
    final last = tokens.lastIn(parent.range);
    return last != null &&
        last.type == 'property' &&
        last.text == 'values' &&
        last.start != position;
  }

  /// Whether reference [loc] to a class names the superclass of a mixin
  /// application class, as `A` does in `class B = A with M;`.
  ///
  /// Only there does `with` follow the type inside the type's parent node. In
  /// `class B extends A with M`, the parent node of `A` is `extends A`. The
  /// server has no token for the `class` of a mixin application class.
  ///
  /// Returns `null` when the tokens or the syntax node of [loc] are unknown.
  bool? isMixinApplicationSuperclass(Location loc) {
    final path = SourceIndex.pathOf(loc.uri);
    final tokens = semanticTokens(path);
    final type = selectionRangeAt(path, loc.range.start);
    final declaration = type?.parent;
    // A file whose tokens the server failed to send has an empty list.
    if (tokens?.startingAt(loc.range.start) == null ||
        type == null ||
        declaration == null) {
      return null;
    }
    return tokens!
            .between(type.range.end, declaration.range.end)
            .firstWhereOrNull((t) => !t.isComment)
            ?.isKeywordNamed('with') ??
        false;
  }

  /// Whether reference [loc] to a class is a type pattern rather than a use.
  /// The nodes around it are the type, the pattern it heads (`Circle()`,
  /// `Circle c`) and the pattern's parent. It is a pattern when the parent
  /// starts with `case`, or is a switch-expression arm whose own parent starts
  /// with `switch`. Anything else, or a reference with no nodes, is a use.
  bool isPatternRef(Location loc) {
    final path = SourceIndex.pathOf(loc.uri);
    final position = loc.range.start;
    final tokens = semanticTokens(path);
    final type = selectionRangeAt(path, position);
    final pattern = type?.parent;
    final clause = pattern?.parent;
    if (tokens == null || type == null || pattern == null || clause == null) {
      return false;
    }
    if (type.range.start != position || pattern.range.start != position) {
      return false;
    }
    bool opensWith(SelectionRange node, String keyword) {
      return tokens.startingAt(node.range.start)?.isKeywordNamed(keyword) ??
          false;
    }

    if (opensWith(clause, 'case')) {
      return true;
    }
    final switchNode = clause.parent;
    return clause.range.start == position &&
        switchNode != null &&
        opensWith(switchNode, 'switch');
  }
}
