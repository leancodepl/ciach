import 'package:pro_lsp/pro_lsp.dart' show Position, Range;

/// A declaration in the outline the server publishes for a file
/// (`dart/textDocument/publishOutline`).
///
/// Unlike a `DocumentSymbol`, it knows the analyzer's kind, the signature, and
/// a [range] that includes the doc comment and annotations. [codeRange] equals
/// the document symbol's `range`, [OutlineElement.range] its `selectionRange`.
final class Outline {
  const Outline({
    required this.element,
    required this.range,
    required this.codeRange,
    required this.children,
  });

  factory Outline.fromJson(Map<String, Object?> json) => .new(
    element: .fromJson(json['element']! as Map<String, Object?>),
    range: .fromJson(json['range']! as Map<String, Object?>),
    // Older servers do not send `codeRange`.
    codeRange: switch (json['codeRange']) {
      final Map<String, Object?> codeRange => .fromJson(codeRange),
      _ => .fromJson(json['range']! as Map<String, Object?>),
    },
    children: [
      if (json['children'] case final List<Object?> children)
        for (final child in children.cast<Map<String, Object?>>())
          .fromJson(child),
    ],
  );

  final OutlineElement element;

  /// The declaration with its doc comment and annotations.
  final Range range;

  /// The declaration without doc comment or annotations. For `int a = 1, b;`
  /// it covers only the one declarator.
  final Range codeRange;

  final List<Outline> children;

  /// Whether the declaration has a doc comment or annotations.
  bool get hasLeadingMetadata =>
      range.start.line < codeRange.start.line ||
      (range.start.line == codeRange.start.line &&
          range.start.character < codeRange.start.character);

  /// Where the name starts, or the `factory` of `factory() => …`, which has no
  /// name.
  Position get nameStart => element.range?.start ?? codeRange.start;

  /// This node and every node nested in it.
  Iterable<Outline> get descendants sync* {
    yield this;
    for (final child in children) {
      yield* child.descendants;
    }
  }
}

/// The declaration an [Outline] node describes.
final class OutlineElement {
  const OutlineElement({
    required this.kind,
    required this.name,
    this.range,
    this.parameters,
    this.returnType,
    this.typeParameters,
  });

  factory OutlineElement.fromJson(Map<String, Object?> json) => .new(
    kind: .fromWire(json['kind'] as String? ?? ''),
    name: json['name'] as String? ?? '',
    range: switch (json['range']) {
      final Map<String, Object?> range => .fromJson(range),
      _ => null,
    },
    parameters: json['parameters'] as String?,
    returnType: json['returnType'] as String?,
    typeParameters: json['typeParameters'] as String?,
  );

  final OutlineKind kind;

  /// The name. A constructor's includes its class (`Foo.named`); an unnamed
  /// extension's is `extension on <Type>`.
  final String name;

  /// The range of the name, or of the `on` type for an unnamed extension.
  final Range? range;

  /// The parameter list as written, e.g. `(int a, {required int b})`.
  final String? parameters;

  /// The declared return type, or a variable's type.
  final String? returnType;

  /// The type parameters as written, e.g. `<T extends Object>`.
  final String? typeParameters;

  /// Whether this is an unnamed extension. The server names it after its
  /// `on` type, dropping type parameters: `extension<T> on List<T>` becomes
  /// `extension on List<T>`. In Dart 3.10 the name is `<unnamed extension>`.
  bool get isUnnamedExtension =>
      kind == .extension &&
      (name.startsWith('extension on ') || name == '<unnamed extension>');

  /// Whether this declares something. The server also lists `test(...)` and
  /// `group(...)` calls, and calls to functions annotated `@isTest` or
  /// `@isTestGroup`, which the document symbols mirror as methods.
  bool get isDeclaration => kind != .unitTestGroup && kind != .unitTestTest;
}

/// Declaration kinds as the outline sends them.
enum OutlineKind {
  class$('CLASS'),
  classTypeAlias('CLASS_TYPE_ALIAS'),
  compilationUnit('COMPILATION_UNIT'),
  constructor('CONSTRUCTOR'),
  enum$('ENUM'),
  enumConstant('ENUM_CONSTANT'),
  extension('EXTENSION'),
  extensionType('EXTENSION_TYPE'),
  field('FIELD'),
  function('FUNCTION'),
  functionTypeAlias('FUNCTION_TYPE_ALIAS'),
  getter('GETTER'),
  method('METHOD'),
  mixin('MIXIN'),
  setter('SETTER'),
  topLevelVariable('TOP_LEVEL_VARIABLE'),
  typeAlias('TYPE_ALIAS'),
  unitTestGroup('UNIT_TEST_GROUP'),
  unitTestTest('UNIT_TEST_TEST'),

  other('');

  const OutlineKind(this.wire);

  final String wire;

  static OutlineKind fromWire(String wire) =>
      values.firstWhere((k) => k.wire == wire, orElse: () => other);
}
