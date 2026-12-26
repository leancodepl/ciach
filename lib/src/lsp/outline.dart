import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Position, Range, SymbolKind;

/// A declaration in the outline the server publishes for a file
/// (`dart/textDocument/publishOutline`).
///
/// Unlike its [symbol], it knows the analyzer's kind, the signature, and a
/// [range] that includes the doc comment and annotations.
final class Outline {
  Outline({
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

  /// The symbol that `textDocument/documentSymbol` returns for this
  /// declaration. The server makes the outline and the symbols from the same
  /// data.
  late final DocumentSymbol symbol = .new(
    name: element.name,
    detail: element.parameters,
    kind: element.kind.symbolKind,
    range: codeRange,
    selectionRange: element.range ?? codeRange,
    children: [for (final child in children) child.symbol],
  );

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
  class$('CLASS', .class$),
  classTypeAlias('CLASS_TYPE_ALIAS', .class$),
  compilationUnit('COMPILATION_UNIT', .file),
  constructor('CONSTRUCTOR', .constructor),
  enum$('ENUM', .enum$),
  enumConstant('ENUM_CONSTANT', .enum$),
  extension('EXTENSION', .namespace),
  extensionType('EXTENSION_TYPE', .namespace),
  field('FIELD', .field),
  function('FUNCTION', .function),
  functionTypeAlias('FUNCTION_TYPE_ALIAS', .class$),
  getter('GETTER', .property),
  method('METHOD', .method),
  mixin('MIXIN', .class$),
  setter('SETTER', .property),
  topLevelVariable('TOP_LEVEL_VARIABLE', .variable),
  typeAlias('TYPE_ALIAS', .object),
  unitTestGroup('UNIT_TEST_GROUP', .method),
  unitTestTest('UNIT_TEST_TEST', .method),

  /// A kind that ciach doesn't know, and never reports.
  other('', .file);

  const OutlineKind(this.wire, this.symbolKind);

  final String wire;

  /// The kind that the server gives the document symbol of the declaration.
  final SymbolKind symbolKind;

  static OutlineKind fromWire(String wire) =>
      values.firstWhere((k) => k.wire == wire, orElse: () => other);
}
