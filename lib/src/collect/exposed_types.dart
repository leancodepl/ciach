/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/declaration_signatures.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// The members of a private type that other libraries can reach through a
/// public declaration.
enum ExposedMembers {
  /// The instance members, which a value of the type or of a public subtype
  /// lets other libraries call.
  instance,

  /// All of them, constructors and static members included, which a public
  /// type alias of the type lets other libraries call.
  all,
}

/// The name of a type as a declaration names it. A private name belongs to
/// the library that declares it, so two libraries can each declare `_State`.
final class TypeName {
  const TypeName(this.name, {this.library});

  final String name;

  /// The path of the library that declares a private [name]; `null` for a
  /// public one.
  final String? library;

  @override
  bool operator ==(Object other) =>
      other is TypeName && other.name == name && other.library == library;

  @override
  int get hashCode => Object.hash(name, library);
}

/// Which types code outside a group of files can reach through the
/// declarations that it can name: other libraries through the public
/// declarations of a library, or other packages through the API of the
/// packages in `exported-packages`.
///
/// A declaration that outside code can name exposes each type that its
/// signature or header names, such as the return type of a public function.
/// When its signature leaves the type of a value open, through `dynamic`, a
/// bare `Function` or a type parameter, the types that its body names count
/// too, since a caller may receive any of them. A type that outside code
/// reaches in turn exposes the types that the signatures of its public
/// members name.
final class ExposedTypes {
  ExposedTypes(this._client, this._sources);

  final LspClient _client;
  final SourceIndex _sources;
  final _packages = PackageResolver();

  static const _unreadLibrary =
      'Could not read the library; the members of its private types count as public.';

  static const _unreadApi =
      'Could not read the API of the packages in `exported-packages`; the members of every type in them count as reachable.';

  late final _outlines = CachedMap<String, Future<Outline>>(
    (path) => _client.outline(File(path).uri),
  );

  /// The private types that each library exposes, by the path of the
  /// library; `null` when a file of it can't be read.
  late final _exposedIn =
      CachedMap<String, Future<Map<TypeName, ExposedMembers>?>>(_readLibrary);

  late final _tokens = CachedMap<String, Future<List<SemanticToken>>>(
    (path) async =>
        _sources.semanticTokens(path) ??
        await _client.semanticTokens(File(path).uri, _sources.lines(path)),
  );

  late final _signatures = DeclarationSignatures(_client);

  /// The private types declared in [path], whose outline is [unit], whose
  /// members a public declaration exposes, and which of them it exposes; all
  /// of them when the library can't be read.
  Future<Map<String, ExposedMembers>> of(String path, Outline unit) async {
    final types = unit.children
        .map((type) => type.element)
        .where(_isExposablePrivateType);
    if (types.isEmpty) {
      return const {};
    }
    _outlines[path] = .value(unit);
    final exposed = await libraryOf(path, _packages)?.let(_exposedIn.get);
    return switch (exposed) {
      null => {for (final type in types) type.name: .all},
      _ => {
        for (final type in types) type.name: ?exposed[nameIn(path, type.name)],
      },
    };
  }

  /// Returns the types declared in [files] that code outside them can't name
  /// but can reach, where [isVisible] tells whether outside code can name a
  /// top-level declaration of a file. Returns `null` when a file can't be
  /// read.
  Future<Set<TypeName>?> reachableIn(
    Set<String> files, {
    required bool Function(String path, String name) isVisible,
  }) async {
    try {
      return (await _reachedIn(files, isVisible)).keys.toSet();
    } on LspRequestException catch (e) {
      recordProblem(_unreadApi, e, path: files.first);
      return null;
    }
  }

  /// Returns the name [name] as a declaration in [path] names it.
  TypeName nameIn(String path, String name) => .new(
    name,
    library: isPrivateName(name) ? libraryOf(path, _packages) ?? path : null,
  );

  /// Whether [element] is a private class, mixin, enum or extension type,
  /// whose members a public declaration may expose.
  static bool _isExposablePrivateType(OutlineElement element) =>
      const <OutlineKind>{
        .class$,
        .mixin,
        .enum$,
        .extensionType,
      }.contains(element.kind) &&
      isPrivateName(element.name);

  /// Whether [element] declares a type that a signature can name.
  static bool _isTypeLike(OutlineElement element) => const <OutlineKind>{
    .class$,
    .mixin,
    .enum$,
    .extensionType,
    .typeAlias,
    .functionTypeAlias,
    .classTypeAlias,
  }.contains(element.kind);

  Future<Map<TypeName, ExposedMembers>?> _readLibrary(String library) async {
    try {
      return await _reachedIn(
        filesOfLibrary(library, _packages).toSet(),
        (_, name) => !isPrivateName(name),
      );
    } on LspRequestException catch (e) {
      recordProblem(_unreadLibrary, e, path: library);
      return null;
    }
  }

  /// Returns the types declared in [files] that outside code can't name but
  /// can reach, and which of their members it reaches.
  ///
  /// Starts from the declarations that outside code can name, and reads the
  /// members of a type only once outside code reaches it.
  Future<Map<TypeName, ExposedMembers>> _reachedIn(
    Set<String> files,
    bool Function(String path, String name) isVisible,
  ) async {
    final declarations = [
      for (final path in files)
        for (final node in (await _outlines[path]).children)
          _Declaration(path, node),
    ];
    bool isVisibleDeclaration(_Declaration declaration) =>
        isVisible(declaration.path, declaration.node.element.name);
    final visible = declarations.where(isVisibleDeclaration);
    final hidden = declarations
        .whereNot(isVisibleDeclaration)
        .where((declaration) => _isTypeLike(declaration.node.element))
        .groupListsBy(
          (declaration) =>
              nameIn(declaration.path, declaration.node.element.name),
        );
    if (hidden.isEmpty) {
      return const {};
    }
    final scope = _Scope(isVisible, hidden.keys.toSet());
    final reached = <TypeName, ExposedMembers>{};
    for (
      var mentions = await _mentionsByAll(visible, scope);
      mentions.isNotEmpty;
    ) {
      final newlyReached = <TypeName>{};
      for (final _Mention(:name, :members) in mentions) {
        switch (reached[name]) {
          case null:
            reached[name] = members;
            newlyReached.add(name);
          case .instance when members == .all:
            reached[name] = .all;
          case _:
        }
      }
      mentions = await _mentionsByAll([
        for (final name in newlyReached) ...hidden[name]!,
      ], scope);
    }
    return reached;
  }

  Future<Iterable<_Mention>> _mentionsByAll(
    Iterable<_Declaration> declarations,
    _Scope scope,
  ) async => (await Future.wait(
    declarations.map((declaration) => _mentionsBy(declaration, scope)),
  )).flattened;

  /// Returns the types that the top-level [declaration] names where outside
  /// code can reach them.
  Future<Iterable<_Mention>> _mentionsBy(
    _Declaration declaration,
    _Scope scope,
  ) async {
    final _Declaration(:path, :node) = declaration;
    final tokens = await _tokens[path];
    return switch (node.element) {
      OutlineElement(isUnnamedExtension: true) => const [],
      OutlineElement(
        kind: .class$ || .mixin || .enum$ || .extension || .extensionType,
      ) =>
        await _typeMentions(path, node, tokens, scope),
      OutlineElement(
        kind: .typeAlias || .functionTypeAlias || .classTypeAlias,
      ) =>
        _aliasMentions(path, node, tokens, scope),
      OutlineElement(
        kind: .function || .getter || .setter || .topLevelVariable,
        :final name,
      )
          when scope.isVisible(path, name) =>
        [
          for (final type in await _exposedNames(
            path,
            node,
            null,
            tokens,
            scope,
          ))
            _Mention(type),
        ],
      _ => const [],
    };
  }

  Future<Iterable<_Mention>> _typeMentions(
    String path,
    Outline node,
    List<SemanticToken> tokens,
    _Scope scope,
  ) async {
    final members = await Future.wait(
      node.children
          .where((member) => _isPublicMember(member, node.element.name))
          .map((member) => _exposedNames(path, member, node, tokens, scope)),
    );
    return [
      for (final name in {
        ..._headerNames(path, node, tokens, scope),
        ...members.flattened,
      })
        _Mention(name),
    ];
  }

  /// Returns the types in the type alias [node]. The type that a type alias
  /// names first is exposed with all of its members, since outside code can
  /// call its constructors and static members through the alias.
  Iterable<_Mention> _aliasMentions(
    String path,
    Outline node,
    List<SemanticToken> tokens,
    _Scope scope,
  ) {
    final element = node.element;
    // A function type alias can name a type before its own name:
    // `typedef _A F();`.
    final names = _namesAmong(
      path,
      tokens.between(node.codeRange.start, node.codeRange.end),
      scope,
    );
    if (element.kind != .typeAlias) {
      return names.map(_Mention.new);
    }
    final aliased = _typeParametersEnd(path, element)?.let(
      (end) => tokens
          .between(end, node.codeRange.end)
          .firstWhereOrNull((token) => !token.isComment),
    );
    return names.map(
      (name) => _Mention(
        name,
        aliased == null || name.name == aliased.text ? .all : .instance,
      ),
    );
  }

  /// Returns the types in the header of the type [node] that it exposes, such
  /// as `_A` in `class B extends _A`. A bound counts only when the type uses
  /// its type parameters, and the `on` type of an extension never does. A
  /// type that a concrete class implements counts too: removing one of its
  /// members also removes the override.
  Set<TypeName> _headerNames(
    String path,
    Outline node,
    List<SemanticToken> tokens,
    _Scope scope,
  ) {
    final element = node.element;
    final nameEnd = element.range!.end;
    final bodyStart =
        node.children.firstOrNull?.range.start ?? node.codeRange.end;
    final listEnd = _typeParametersEnd(path, element);
    if (listEnd == null) {
      return _namesAmong(path, tokens.between(nameEnd, bodyStart), scope);
    }
    final usesTypeParameters = tokens
        .between(listEnd, node.codeRange.end)
        .any((token) => token.type == 'typeParameter');
    return _namesAmong(path, [
      if (usesTypeParameters) ...tokens.between(nameEnd, listEnd),
      if (element.kind != .extension) ...tokens.between(listEnd, bodyStart),
    ], scope);
  }

  /// Returns where the type parameters of [element] end in [path], or where
  /// its name ends when it has none; `null` when the source doesn't match the
  /// text that the outline gives for them.
  Position? _typeParametersEnd(String path, OutlineElement element) {
    final nameEnd = element.range!.end;
    final typeParameters = element.typeParameters;
    if (typeParameters == null || typeParameters.isEmpty) {
      return nameEnd;
    }
    final start = _sources.offsetOf(path, nameEnd);
    // The outline gives the type parameters as text without line breaks:
    // `<T extends _S, U>`. Matching its characters with any whitespace in
    // between finds where the list ends in the source.
    final list = RegExp(
      [
        '',
        ...typeParameters.replaceAll(RegExp(r'\s'), '').split(''),
      ].map(RegExp.escape).join(r'\s*'),
    );
    return start
        ?.let((start) => list.matchAsPrefix(_sources.content(path), start))
        ?.end
        .let((end) => _sources.positionOf(path, end));
  }

  /// Returns the types that the function, variable or member [node], declared
  /// in [owner] when it is a member, exposes: those that its signature names,
  /// and those that its body names when the signature leaves a type open.
  Future<Set<TypeName>> _exposedNames(
    String path,
    Outline node,
    Outline? owner,
    List<SemanticToken> tokens,
    _Scope scope,
  ) async {
    final signature = await _signatures.of(path, node.element);
    final names = _namesIn(path, signature ?? '', scope);
    final inBody = _namesAmong(
      path,
      tokens.between(node.codeRange.start, node.codeRange.end),
      scope,
    );
    if (inBody.difference(names).isEmpty) {
      return names;
    }
    return await _signatures.leavesTypeOpen(path, node, owner, signature)
        ? names.union(inBody)
        : names;
  }

  /// Whether outside code can name [member] of the type [type].
  static bool _isPublicMember(Outline member, String type) =>
      !isPrivateName(switch (member.element) {
        OutlineElement(kind: .constructor, :final name) => constructorName(
          name,
          type,
        ),
        OutlineElement(:final name) => name,
      });

  /// Returns the types of [scope] that [tokens] name.
  Set<TypeName> _namesAmong(
    String path,
    Iterable<SemanticToken> tokens,
    _Scope scope,
  ) => {
    for (final token in tokens)
      if (!token.isComment) ?scope.lookUp(nameIn(path, token.text)),
  };

  /// Returns the types of [scope] that [text], such as a signature that the
  /// outline or a hover gives, names.
  Set<TypeName> _namesIn(String path, String text, _Scope scope) => {
    for (final match in _identifier.allMatches(text))
      ?scope.lookUp(nameIn(path, match[0]!)),
  };
}

/// The types that a scan looks for, and which declarations outside code can
/// name.
final class _Scope {
  _Scope(this.isVisible, this.hidden);

  /// Whether outside code can name a top-level declaration of a file by its
  /// name.
  final bool Function(String path, String name) isVisible;

  /// The types declared in the scanned files that outside code can't name.
  final Set<TypeName> hidden;

  /// Returns [name] when it is one of [hidden].
  TypeName? lookUp(TypeName name) => hidden.contains(name) ? name : null;
}

/// A type that a declaration names where outside code can reach it, once
/// outside code reaches the declaration.
final class _Mention {
  const _Mention(this.name, [this.members = .instance]);

  final TypeName name;

  /// The members of [name] that the declaration exposes.
  final ExposedMembers members;
}

/// A top-level declaration: its outline [node] in the file [path].
final class _Declaration {
  const _Declaration(this.path, this.node);

  final String path;
  final Outline node;
}

/// An identifier in a signature, which the outline and a hover give only as
/// text.
final _identifier = RegExp(r'(?<![\w$])[A-Za-z_$][\w$]*');
