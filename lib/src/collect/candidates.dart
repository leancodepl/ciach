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
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, SymbolKind;

/// The position of a declaration's name.
typedef DeclarationPosition = ({String path, Position name});

/// A file path paired with a declaration name, used as a map key to look up
/// per-declaration facts gathered by the remove-safety pre-pass.
final class DeclKey {
  const DeclKey(this.path, this.name);

  final String path;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is DeclKey && other.path == path && other.name == name;

  @override
  int get hashCode => Object.hash(path, name);
}

/// How a candidate's references classify it.
enum RefStatus {
  /// At least one real (non-doc-comment) reference.
  used,

  /// No real references, but at least one dartdoc `[Xxx]` comment link.
  docOnly,

  /// No references of any kind.
  unused,
}

/// A declaration to check: the symbol plus enough context to query references
/// for it and to report it later.
final class Candidate {
  const Candidate({
    required this.uri,
    required this.path,
    required this.symbol,
    required this.outline,
    required this.container,
    required this.isEnumValue,
    required this.isPreventInstantiationCtor,
    this.containerSymbol,
    this.containerOutline,
    this.isInExposedType = false,
    this.isVisibleForTesting = false,
  });

  final Uri uri;
  final String path;
  final DocumentSymbol symbol;

  final Outline outline;
  final String? container;

  /// The symbol [container] names, so a member can be placed against its type's
  /// header or body.
  final DocumentSymbol? containerSymbol;

  final Outline? containerOutline;
  final bool isEnumValue;
  final bool isPreventInstantiationCtor;

  /// `extension on T { … }`: nothing can name it, so it gets no reference
  /// query. The server calls it `extension on T`.
  bool get isUnnamedExtension => outline.element.isUnnamedExtension;

  /// `extension type Name(…)`: a type, named like a class.
  bool get isExtensionType => outline.element.kind == .extensionType;

  bool get isExtension => outline.element.kind == .extension;

  bool get isMixin => outline.element.kind == .mixin;

  /// `typedef Name = Type;` or a function type alias. A mixin application
  /// class (`class C = B with M;`) is a class, not a type alias.
  bool get isTypeAlias => const <OutlineKind>{
    .typeAlias,
    .functionTypeAlias,
  }.contains(outline.element.kind);

  bool get isExtensionMember => containerSymbol?.kind == .namespace;

  /// Whether this is a member of an extension. [isExtensionMember] is true for
  /// the members of an extension type too.
  bool get isInExtension => containerOutline?.element.kind == .extension;

  /// Whether this is a function that a member of [container] declares in its
  /// body. The server calls such a function a function, and a member a method.
  bool get isLocalFunctionOfMember =>
      container != null && outline.element.kind == .function;

  /// Whether this is a member that other code can use only when it can use the
  /// type that declares it. Code uses the members of an extension without
  /// naming it, and only the library of a private name can use it.
  bool get isUsedThroughType =>
      container != null && !isInExtension && !hasPrivateName;

  /// Whether this is a member of a class or a mixin. A constructor isn't a
  /// member.
  bool get isClassOrMixinMember =>
      const <OutlineKind>{
        .class$,
        .mixin,
      }.contains(containerOutline?.element.kind) &&
      symbol.kind != .constructor;

  /// Whether this is a member of a private type that a public declaration
  /// of its library exposes, so other libraries can reach it: a value of the
  /// type lets them call its instance members, and a type alias names all of
  /// them.
  final bool isInExposedType;

  /// Whether `@visibleForTesting` from `package:meta` annotates this
  /// declaration or the type that declares it.
  final bool isVisibleForTesting;

  bool get isInUnnamedExtension =>
      containerOutline?.element.isUnnamedExtension ?? false;

  /// Whether this is an unnamed extension or one of its members, which no
  /// other library can use.
  bool get belongsToUnnamedExtension =>
      isUnnamedExtension || isInUnnamedExtension;

  /// Whether this declaration's own name starts with `_`. An unnamed
  /// constructor's name is `new`.
  bool get hasPrivateName => isPrivateName(symbol.declarationName(container));

  /// Whether this is a member of a type whose name starts with `_` and that
  /// no public declaration of its library exposes.
  bool get isInPrivateType =>
      !isInExposedType && (container?.let(isPrivateName) ?? false);

  /// Whether this declaration is private: by its own name, as an unnamed
  /// extension or one of its members, or as a member of a private type.
  bool get isPrivate =>
      hasPrivateName || belongsToUnnamedExtension || isInPrivateType;

  /// Whether this is a class, enum, mixin or extension type. Extensions are
  /// left out because code uses their members without naming them.
  bool get isType =>
      container == null && typeLikeKinds.contains(symbol.kind) && !isExtension;

  /// Whether [location], such as a definition that the server returns, points
  /// at this candidate's name.
  bool isNamedAt(Location location) => nameLocation.covers(location);

  /// The location of this declaration's name.
  Location get nameLocation =>
      .new(uri: uri.toString(), range: symbol.selectionRange);

  /// The location of the name of the type that declares this member.
  Location? get containerLocation => containerSymbol?.let(
    (type) => .new(uri: uri.toString(), range: type.selectionRange),
  );

  /// The kind that a finding for this declaration is reported with.
  SymbolKind get reportedKind => symbol.reportedKind(
    parentIsEnum: isEnumValue,
    isExtensionType: isExtensionType,
    isMixin: isMixin,
    isTypeAlias: isTypeAlias,
  );

  /// Whether this is a function, method or constructor whose signature only
  /// its calls use: not an operator, and not a `call` method, which an object
  /// passed as a function also uses.
  bool get declaresReportableParameters =>
      const <SymbolKind>{
        .function,
        .method,
        .constructor,
      }.contains(symbol.kind) &&
      !symbol.isOperator &&
      !symbol.isCallMethod;

  /// The container of this function's parameters in the report, such as
  /// `C.new` for a constructor.
  String get parameterContainer {
    final name = symbol.declarationName(container);
    return container?.let((c) => '$c.$name') ?? name;
  }

  /// This candidate's own `(path, name)` key.
  DeclKey get key => .new(path, symbol.name);

  /// The position of this declaration's name.
  DeclarationPosition get namePosition =>
      (path: path, name: symbol.selectionRange.start);

  /// The `(path, container)` key of this candidate's enclosing declaration,
  /// or `null` when it has no container.
  DeclKey? get containerKey => container?.let((c) => .new(path, c));
}
