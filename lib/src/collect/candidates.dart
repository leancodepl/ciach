/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:io';

import 'package:ciach/src/collect/flutter_gen_asset.dart';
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
    required this.path,
    required this.symbol,
    required this.outline,
    this.parent,
    this.isInExposedType = false,
    this.isVisibleForTesting = false,
    this.asset,
  });

  final String path;
  final DocumentSymbol symbol;

  final Outline outline;

  /// The type or extension around this declaration, or `null` at the top
  /// level.
  final Candidate? parent;

  Uri get uri => File(path).uri;

  /// The name of [parent].
  String? get container => parent?.symbol.name;

  bool get isEnumValue => outline.element.kind == .enumConstant;

  bool get isPreventInstantiationCtor =>
      parent?.symbol.children?.let(symbol.isPreventInstantiationMarker) ??
      false;

  /// `extension on T { … }`: nothing can name it, so it gets no reference
  /// query. The server calls it `extension on T`.
  bool get isUnnamedExtension => outline.element.isUnnamedExtension;

  /// `extension type Name(…)`: a type, named like a class.
  bool get isExtensionType => outline.element.kind == .extensionType;

  bool get isExtension => outline.element.kind == .extension;

  /// `typedef Name = Type;` or a function type alias. A mixin application
  /// class (`class C = B with M;`) is a class, not a type alias.
  bool get isTypeAlias => const <OutlineKind>{
    .typeAlias,
    .functionTypeAlias,
  }.contains(outline.element.kind);

  bool get isExtensionMember => parent?.symbol.kind == .namespace;

  /// Whether this is a member of an extension. [isExtensionMember] is true for
  /// the members of an extension type too.
  bool get isInExtension => parent?.isExtension ?? false;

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
      }.contains(parent?.outline.element.kind) &&
      symbol.kind != .constructor;

  /// Whether this is a member of a private type that a public declaration
  /// of its library exposes, so other libraries can reach it: a value of the
  /// type lets them call its instance members, and a type alias names all of
  /// them.
  final bool isInExposedType;

  /// Whether `@visibleForTesting` from `package:meta` annotates this
  /// declaration or the type that declares it.
  final bool isVisibleForTesting;

  /// The asset that this declaration stands for, or `null` when FlutterGen
  /// didn't generate it for one.
  final FlutterGenAsset? asset;

  /// Whether a use at [position] in the file at [path] doesn't show that code
  /// uses this declaration: a use inside the declaration itself, or a use of an
  /// [asset] in its FlutterGen file, whose `values` getters list every asset.
  bool isOwnUse({required String path, required Position position}) =>
      path == this.path && (asset != null || outline.range.contains(position));

  bool get isInUnnamedExtension => parent?.isUnnamedExtension ?? false;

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

  /// The location of this declaration's name.
  Location get nameLocation =>
      .new(uri: uri.toString(), range: symbol.selectionRange);

  /// Whether [location], such as a definition that the server returns, points
  /// at this candidate's name.
  bool isNamedAt(Location location) => nameLocation.covers(location);

  /// The kind that a finding for this declaration is reported with. The
  /// document symbols give an enum value the kind of an enum, a mixin and a
  /// function type alias that of a class, and an extension type that of an
  /// extension.
  SymbolKind get reportedKind => switch (outline.element.kind) {
    .typeAlias || .functionTypeAlias => .object,
    .enumConstant => .enumMember,
    .mixin => .interface$,
    .extensionType => .struct,
    _ => symbol.kind,
  };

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
