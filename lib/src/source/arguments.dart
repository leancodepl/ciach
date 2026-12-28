/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/patterns.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The arguments of a call: the named ones by their names, and the positional
/// ones in order.
typedef Arguments = ({
  ListEntries list,
  Map<String, TokenRange> named,
  List<TokenRange> positional,
});

extension ArgumentOf on Arguments {
  /// Returns the argument that passes [parameter], or `null` when the call
  /// passes none.
  TokenRange? argumentOf(Parameter parameter) => parameter.isNamed
      ? named[parameter.label]
      : positional.elementAtOrNull(parameter.index);
}

extension CallArguments on SourceIndex {
  /// Returns the arguments of the call at [ref], or `null` when [ref] doesn't
  /// call what it names, as in `f(1)`, `c.m(1)` or `C.named(1)`, but tears it
  /// off, as in `list.forEach(f)`, `C.new` or `f<int>`.
  ///
  /// Also returns `null` when the syntax of the file is unknown.
  Arguments? argumentsOf(Location ref) {
    final open = _argumentListAfter(ref);
    if (open == null) {
      return null;
    }
    return _argumentsIn(SourceIndex.pathOf(ref.uri), open);
  }

  /// Returns the constructor of [type] in [path] that a `this(…)` call passes
  /// the [read] of a parameter to, and the parameter that receives it. Returns
  /// `null` when [read] is no argument of such a call by itself.
  ({Outline constructor, Parameter parameter})? redirectionOf(
    String path,
    Outline type,
    SemanticToken read,
  ) {
    final value = tokenAt(path, read.start);
    final open = value?.let(Parameters.argumentListOf);
    final name = switch (open?.previous) {
      Token(lexeme: 'this') => 'new',
      Token(
        previous: Token(previous: Token(lexeme: 'this'), lexeme: '.'),
        :final lexeme,
      ) =>
        lexeme,
      _ => null,
    };
    if (name == null || !isConstructorInitializer(path, open!)) {
      return null;
    }
    final constructor = type.children.firstWhereOrNull(
      (member) =>
          member.element.kind == .constructor &&
          member.symbol.declarationName(type.element.name) == name,
    );
    if (constructor == null) {
      return null;
    }
    final arguments = _argumentsIn(path, open);
    return parameterListOf(path, constructor)?.parameters
        .firstWhereOrNull(
          (parameter) => arguments.argumentOf(parameter)?.last == value,
        )
        ?.let((parameter) => (constructor: constructor, parameter: parameter));
  }

  Arguments _argumentsIn(String path, Token open) {
    final list = argumentEntriesOf(path, open);
    return (
      list: list,
      named: {
        for (final argument in list.entries)
          ?labelOf(argument)?.lexeme: argument,
      },
      positional: list.entries
          .where((argument) => labelOf(argument) == null)
          .toList(),
    );
  }

  /// Returns the `(` of the argument list that follows [ref] and its type
  /// arguments.
  Token? _argumentListAfter(Location ref) {
    if (tokenAtRef(ref) == null) {
      return null;
    }
    final path = SourceIndex.pathOf(ref.uri);
    final next = offsetOf(
      path,
      ref.range.end,
    )?.let(tokens(path).from)?.afterTypeArguments;
    return next?.lexeme == '(' && !isInPattern(next!) ? next : null;
  }
}
