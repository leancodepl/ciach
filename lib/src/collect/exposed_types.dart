/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/declaration_signatures.dart';
import 'package:ciach/src/collect/top_level_name.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/parsers.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:petitparser/petitparser.dart' hide Token;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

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

/// Which types code outside a group of files can reach through the
/// declarations that it can name: other libraries through the public
/// declarations of a library, or other packages through the API of the
/// packages in `exported-packages`.
///
/// A declaration that outside code can name exposes each type that its
/// signature or header names, such as the return type of a public function.
/// When its signature lets a caller receive a value of any type, such as
/// through `dynamic`, the types that its body names count too. Each
/// declaration that outside code reaches exposes types the same way, and a
/// type does so through its public members.
final class ExposedTypes {
  ExposedTypes(this._client, this._sources);

  final LspClient _client;
  final SourceIndex _sources;
  final _packages = PackageResolver();

  static const _unreadLibrary =
      'Could not read the library; the members of its private types count as public.';

  static const _unreadApi =
      'Could not read the API of the packages in `exported-packages`; the members of every type in them count as reachable.';

  /// The library of each file. Finding it reads the file, and [nameIn] needs it
  /// for every private name in the file.
  late final _libraries = CachedMap<String, String?>(
    (path) => libraryOf(path, _packages),
  );

  /// The private types that each library exposes, by the path of the
  /// library; `null` when a file of it can't be read.
  late final _exposedIn =
      CachedMap<String, Future<Map<TopLevelName, ExposedMembers>?>>(
        _readLibrary,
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
    final exposed = await _libraries[path]?.let(_exposedIn.get);
    return switch (exposed) {
      null => {for (final type in types) type.name: .all},
      _ => {
        for (final type in types) type.name: ?exposed[nameIn(path, type.name)],
      },
    };
  }

  /// Returns the declarations in [files] that code outside them can't name
  /// but can reach, where [isVisible] tells whether outside code can name a
  /// top-level declaration of a file. Outside code also reaches each
  /// declaration that [unreadFiles] name. Returns `null` when the server can't
  /// read a file.
  Future<Set<TopLevelName>?> reachableIn(
    Set<String> files, {
    required bool Function(String path, String name) isVisible,
    Iterable<String> unreadFiles = const [],
  }) async {
    try {
      return (await _reachedIn(
        files,
        isVisible,
        unreadFiles: unreadFiles,
      )).keys.toSet();
    } on _UnreadFile catch (e) {
      recordProblem(_unreadApi, e.cause, path: e.path);
      return null;
    }
  }

  /// Returns the name [name] as a declaration in [path] names it.
  TopLevelName nameIn(String path, String name) => .new(
    name,
    library: isPrivateName(name) ? _libraries[path] ?? path : null,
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

  Future<Map<TopLevelName, ExposedMembers>?> _readLibrary(
    String library,
  ) async {
    try {
      return await _reachedIn(
        filesOfLibrary(library, _packages).toSet(),
        (_, name) => !isPrivateName(name),
      );
    } on _UnreadFile catch (e) {
      recordProblem(_unreadLibrary, e.cause, path: library);
      return null;
    }
  }

  /// Returns the declarations in [files] that outside code can't name but
  /// can reach, and which members of each it reaches. Outside code also
  /// reaches each declaration that [unreadFiles] name.
  ///
  /// Starts from the declarations that outside code can name, and reads a
  /// declaration only once outside code reaches it.
  Future<Map<TopLevelName, ExposedMembers>> _reachedIn(
    Set<String> files,
    bool Function(String path, String name) isVisible, {
    Iterable<String> unreadFiles = const [],
  }) async {
    final declarations = [
      for (final path in files)
        for (final node in (await _outlineOf(path)).children)
          _Declaration(path, node),
    ];
    bool isVisibleDeclaration(_Declaration declaration) =>
        isVisible(declaration.path, declaration.node.element.name);
    final visible = declarations.where(isVisibleDeclaration);
    final hidden = declarations
        .whereNot(isVisibleDeclaration)
        .whereNot((declaration) => declaration.node.element.isUnnamedExtension)
        .groupListsBy(
          (declaration) =>
              nameIn(declaration.path, declaration.node.element.name),
        );
    if (hidden.isEmpty) {
      return const {};
    }
    final scope = _Scope(hidden.keys.toSet());
    final reached = <TopLevelName, ExposedMembers>{};
    for (
      Iterable<_Mention> mentions = [
        ...await _mentionsByAll(visible, scope),
        ...(await _usedIn(unreadFiles, hidden)).map(_Mention.new),
      ];
      mentions.isNotEmpty;
    ) {
      final newlyReached = <TopLevelName>{};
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
    final tokens = await _sources.semanticTokensOf(_client, path);
    // A file with a declaration has tokens, so the request for them failed.
    if (tokens.isEmpty) {
      throw _UnreadFile(
        path,
        const .new('textDocument/semanticTokens/full', 'no semantic tokens'),
      );
    }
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
      ) =>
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
  Set<TopLevelName> _headerNames(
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
  /// its name ends when it has none; `null` when they aren't after its name.
  Position? _typeParametersEnd(String path, OutlineElement element) {
    final nameEnd = element.range!.end;
    if (element.typeParameters?.isEmpty ?? true) {
      return nameEnd;
    }
    final parameters = _sources.tokenAt(path, element.range!.start)?.next;
    return parameters?.lexeme == '<'
        ? parameters?.partner?.end.let((end) => _sources.positionOf(path, end))
        : null;
  }

  /// Returns the types that the function, variable or member [node], declared
  /// in [owner] when it is a member, exposes: those that its signature names,
  /// and those that its body names when a caller may receive any type.
  Future<Set<TopLevelName>> _exposedNames(
    String path,
    Outline node,
    Outline? owner,
    List<SemanticToken> tokens,
    _Scope scope,
  ) async {
    final signature = await _signatures.of(path, node.element);
    final names = _namesIn(
      path,
      signature ?? '',
      scope,
      anyLibrary: _isInferred(node.element),
    );
    final inBody = _namesAmong(
      path,
      tokens.between(node.codeRange.start, node.codeRange.end),
      scope,
    );
    if (inBody.difference(names).isEmpty) {
      return names;
    }
    return await _signatures.letsCallerReceiveAnyType(
          path,
          node,
          owner,
          signature,
        )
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
  Set<TopLevelName> _namesAmong(
    String path,
    Iterable<SemanticToken> tokens,
    _Scope scope,
  ) => {
    for (final token in tokens)
      if (!token.isComment) ?scope.lookUp(nameIn(path, token.text)),
  };

  /// Returns the declarations of [scope] that [text], such as a signature
  /// that the outline or a hover gives, names. With [anyLibrary], a private
  /// name matches the declarations of that name in every library, as in a
  /// type that the server infers from a function of another library.
  Set<TopLevelName> _namesIn(
    String path,
    String text,
    _Scope scope, {
    required bool anyLibrary,
  }) => {
    for (final Token(lexeme: name) in DartTokens.of(
      text,
    ).all.where((token) => token.isWord))
      if (anyLibrary && isPrivateName(name))
        ...scope.named(name)
      else
        ?scope.lookUp(nameIn(path, name)),
  };

  /// Returns which of the [hidden] declarations the files at [paths] use, also
  /// when the server can't tell whether a name refers to one of them.
  Future<Set<TopLevelName>> _usedIn(
    Iterable<String> paths,
    Map<TopLevelName, List<_Declaration>> hidden,
  ) async {
    final names = {for (final name in hidden.keys) name.name};
    final used = <TopLevelName>{};
    await Future.wait([
      for (final path in paths)
        // Tokenizing thousands of files is slow.
        if (_word
            .allMatches(_sources.content(path))
            .any((word) => names.contains(word[0])))
          Future(() async {
            for (final token in DartTokens.of(_sources.content(path)).all) {
              if (!token.isWord || !names.contains(token.lexeme)) {
                continue;
              }
              final name = nameIn(path, token.lexeme);
              if (hidden[name] case final declarations?
                  when !used.contains(name) &&
                      await _mayReferTo(declarations, path, token)) {
                used.add(name);
              }
            }
          }),
    ]);
    return used;
  }

  /// Whether [token] in the file at [path] refers to one of [declarations] or
  /// to a constructor in it, or the server can't tell.
  Future<bool> _mayReferTo(
    List<_Declaration> declarations,
    String path,
    Token token,
  ) async {
    final List<Location> definitions;
    try {
      definitions = await _client.definition(
        File(path).uri,
        _sources.positionOf(path, token.offset),
      );
    } on LspRequestException {
      return true;
    }
    return definitions.isEmpty ||
        definitions.any(
          (definition) => declarations.any(
            (declaration) => declaration.contains(definition),
          ),
        );
  }

  static final _word = identifierPart().plus().toPattern();

  /// Whether the server infers the type of [element], a variable without a
  /// declared type.
  static bool _isInferred(OutlineElement element) => switch (element) {
    OutlineElement(kind: .field || .topLevelVariable, returnType: '') => true,
    _ => false,
  };

  Future<Outline> _outlineOf(String path) =>
      _reading(path, () => _client.outline(File(path).uri));

  /// Returns what [read] returns for [path], and throws an [_UnreadFile] when
  /// the server can't answer.
  static Future<T> _reading<T>(String path, Future<T> Function() read) async {
    try {
      return await read();
    } on LspRequestException catch (e) {
      throw _UnreadFile(path, e);
    }
  }
}

/// The declarations that a scan looks for.
final class _Scope {
  _Scope(this.hidden);

  /// The declarations in the scanned files that outside code can't name.
  final Set<TopLevelName> hidden;

  late final _byName = hidden.groupSetsBy((name) => name.name);

  /// Returns [name] when it is one of [hidden].
  TopLevelName? lookUp(TopLevelName name) =>
      hidden.contains(name) ? name : null;

  /// Returns the declarations of [hidden] named [name] in any library.
  Iterable<TopLevelName> named(String name) => _byName[name] ?? const {};
}

/// A type that a declaration names where outside code can reach it, once
/// outside code reaches the declaration.
final class _Mention {
  const _Mention(this.name, [this.members = .instance]);

  final TopLevelName name;

  /// The members of [name] that the declaration exposes.
  final ExposedMembers members;
}

/// A top-level declaration: its outline [node] in the file [path].
final class _Declaration {
  const _Declaration(this.path, this.node);

  final String path;
  final Outline node;

  /// Whether [location] is in this declaration.
  bool contains(Location location) =>
      SourceIndex.filePathOf(location.uri) == path &&
      node.range.contains(location.range.start);
}

/// A file that the server can't give the outline or the semantic tokens of.
final class _UnreadFile implements Exception {
  const _UnreadFile(this.path, this.cause);

  final String path;
  final LspRequestException cause;
}
