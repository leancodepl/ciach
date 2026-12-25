/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Position, Range, SymbolKind;

/// Symbol kinds that introduce a lexical scope; their name becomes the
/// container for nested members. [SymbolKind.namespace] is an extension.
const typeLikeKinds = <SymbolKind>{.class$, .interface$, .enum$, .namespace};

/// Names of Dart's overloadable operators. The analysis server reports an
/// `operator +`/`operator ==`/… declaration as a plain [SymbolKind.method]
/// named exactly one of these — there is no distinct operator symbol kind —
/// so this is the only reliable way to recognize one.
const _operatorNames = <String>{
  '+',
  '-',
  '*',
  '/',
  '%',
  '~/',
  '&',
  '|',
  '^',
  '~',
  '<<',
  '>>',
  '>>>',
  '<',
  '<=',
  '>',
  '>=',
  '==',
  '[]',
  '[]=',
};

/// Symbol-shape predicates and naming rules, kept off the finder so the
/// classification logic reads as intent rather than mechanics.
extension SymbolChecks on DocumentSymbol {
  /// Whether this is an operator overload (`operator +`, `operator ==`, …).
  bool get isOperator => kind == .method && _operatorNames.contains(name);

  /// Whether this is an operator without parameters, such as `-()` or `~()`.
  bool get isUnaryOperator => isOperator && hasNoParameters;

  /// Whether this is a `call` method, which an object invoked like a function
  /// (`obj(...)`) uses without a reference that the server reports.
  bool get isCallMethod => kind == .method && name == 'call';

  /// Whether this is a private constructor (`Foo._`, `Foo._named`). The server
  /// names constructors with the class included (`Foo`, `Foo.named`), so the
  /// private marker is a segment after the last `.` starting with `_`; the
  /// unnamed constructor (no `.`) is never private here.
  bool get isPrivateConstructor {
    if (kind != .constructor) {
      return false;
    }
    final dot = name.lastIndexOf('.');
    return dot >= 0 && dot + 1 < name.length && name[dot + 1] == '_';
  }

  /// Whether this is a primary constructor's `this : …` body part, which the
  /// server reports as a constructor named `this` — a name no ordinary
  /// constructor can have.
  bool get isPrimaryConstructorBody => kind == .constructor && name == 'this';

  /// Whether the parameter list is empty. The server reports the signature in
  /// [DocumentSymbol.detail] as the parenthesized parameter list (`()`,
  /// `(int a)`, …); if the detail is missing we can't tell the arity, so treat
  /// it as empty to avoid missing the zero-parameter marker.
  bool get hasNoParameters {
    final detail = this.detail?.trim();
    if (detail == null || detail.isEmpty) {
      return true;
    }
    final inner = detail.startsWith('(') && detail.endsWith(')')
        ? detail.substring(1, detail.length - 1).trim()
        : detail;
    return inner.isEmpty;
  }

  /// Whether this is the classic prevent-instantiation marker: a class's sole,
  /// zero-parameter private constructor (`Foo._();`). [siblings] are the
  /// constructor's fellow class members, used to confirm it is the class's
  /// only constructor.
  bool isPreventInstantiationMarker(List<DocumentSymbol> siblings) =>
      isPrivateConstructor &&
      siblings.where((s) => s.kind == .constructor).length == 1 &&
      hasNoParameters;

  /// The kind ciach reports for this symbol. The analysis server tags enum
  /// values with [SymbolKind.enum$] (same as the enum type), so remap them to
  /// [SymbolKind.enumMember] under an enum to match the `enum-value` CLI kind.
  /// It tags mixins with [SymbolKind.class$], so remap them to
  /// [SymbolKind.interface$], the `mixin` CLI kind. It tags a type alias
  /// with [SymbolKind.object] and a function type alias with
  /// [SymbolKind.class$], so remap both to [SymbolKind.object], the `typedef`
  /// CLI kind.
  SymbolKind reportedKind({
    required bool parentIsEnum,
    bool isExtensionType = false,
    bool isMixin = false,
    bool isTypeAlias = false,
  }) => switch (kind) {
    _ when isTypeAlias => .object,
    .enum$ when parentIsEnum => .enumMember,
    .class$ when isMixin => .interface$,
    .namespace when isExtensionType => .struct,
    _ => kind,
  };

  /// The name to report for this symbol.
  ///
  /// The analysis server names constructor symbols with the class included
  /// (`Foo` for the unnamed constructor, `Foo.named` for a named one). The
  /// [container] already carries the class, so strip that prefix and report the
  /// unnamed constructor as `new` — yielding `Foo.named` / `Foo.new` once
  /// combined with the container, rather than `Foo.Foo.named` / `Foo.Foo`.
  String declarationName(String? container) =>
      kind == .constructor ? constructorName(name, container) : name;

  /// The name of this symbol as the report prints it: `name` at the top
  /// level, and `Container.member` inside [container].
  String qualifiedName(String? container) =>
      container?.let(
        (container) => '$container.${declarationName(container)}',
      ) ??
      name;

  /// The symbol's code, body included.
  DeclarationRange get declarationRange => range.toDeclarationRange;
}

extension OutlineChildren on Outline {
  /// The child covering [position].
  Outline? childAt(Position position) =>
      lastCovering(children, position, (child) => child.range);

  /// The node whose name starts at [position], with the node it is declared
  /// in. A name is inside every range around it, so this descends.
  ({Outline node, Outline parent})? namedAt(Position position) {
    var parent = this;
    while (true) {
      final child = parent.childAt(position);
      if (child == null) {
        return null;
      }
      if (child.element.range?.start == position) {
        return (node: child, parent: parent);
      }
      parent = child;
    }
  }
}

extension RangeConversion on Range {
  /// Whether [position] lies within this range, both ends included.
  bool contains(Position position) =>
      start.atOrBefore(position) && position.atOrBefore(end);

  /// This range as a [DeclarationRange].
  DeclarationRange get toDeclarationRange => (
    startLine: start.line,
    startColumn: start.character,
    endLine: end.line,
    endColumn: end.character,
  );
}

extension DeclarationRangeConversion on DeclarationRange {
  /// This range as a [Range] of the analysis server.
  Range get toRange => .new(
    start: .new(line: startLine, character: startColumn),
    end: .new(line: endLine, character: endColumn),
  );
}

/// The last of [items] starting at or before [position], or `null` when none
/// does. [items] must be in source order, as the analysis server reports
/// declarations, which makes this a binary search.
T? lastStartingAtOrBefore<T>(
  List<T> items,
  Position position,
  Position Function(T item) startOf,
) {
  var lo = 0;
  var hi = items.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (startOf(items[mid]).atOrBefore(position)) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo == 0 ? null : items[lo - 1];
}

/// Returns the last of [items] whose range covers [position]. [items] must be
/// in source order and must not overlap, like the declarations at one level of
/// a file.
T? lastCovering<T>(
  List<T> items,
  Position position,
  Range Function(T item) rangeOf,
) => switch (lastStartingAtOrBefore(
  items,
  position,
  (item) => rangeOf(item).start,
)) {
  final item? when position.atOrBefore(rangeOf(item).end) => item,
  _ => null,
};

/// Returns the symbol among [symbols] whose range covers [position].
DocumentSymbol? symbolCovering(
  List<DocumentSymbol> symbols,
  Position position,
) => lastCovering(symbols, position, (symbol) => symbol.range);

/// The symbol among [symbols] and their children whose name starts at
/// [position]: the enclosing symbol at each level is the last one starting at
/// or before it.
DocumentSymbol? symbolNamedAt(
  List<DocumentSymbol> symbols,
  Position position,
) => switch (symbolCovering(symbols, position)) {
  null => null,
  final symbol when symbol.selectionRange.start == position => symbol,
  final symbol => symbol.children?.let(
    (children) => symbolNamedAt(children, position),
  ),
};

/// The order of positions in a file.
extension PositionGeometry on Position {
  /// Whether this position is at or before [end].
  bool atOrBefore(Position end) =>
      line < end.line || (line == end.line && character <= end.character);

  /// Whether this position is before [other].
  bool isBefore(Position other) =>
      line < other.line || (line == other.line && character < other.character);
}

/// Whether [name] (possibly qualified, e.g. `Foo._bar`) is library-private —
/// its simple segment starts with `_`.
bool isPrivateName(String name) => simpleName(name).startsWith('_');

/// The last segment of [name], such as `bar` for the constructor `Foo.bar`,
/// which is the identifier that a use of it spells.
String simpleName(String name) => name.split('.').last;

/// The name of the constructor that the analysis server names [name] in the
/// class [container]: `named` for `Foo.named`, and `new` for `Foo`, the
/// unnamed constructor.
String constructorName(String name, String? container) {
  if (container != null && name.startsWith('$container.')) {
    return name.substring(container.length + 1);
  }
  return name.isEmpty || name == container ? 'new' : name;
}
