/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';

extension ParameterMarkers on SourceIndex {
  /// Returns the parameters of [function] in [path] that `// ciach:` markers
  /// keep, each with those markers.
  ///
  /// A required `this.x` is left out, because only its field is reported, and
  /// `super.x`, because it is never reported.
  Map<SemanticToken, List<MarkerAt>> parameterMarkers(
    String path,
    Outline function,
  ) {
    final markers = ignoreMarkers(path);
    if (markers.isEmpty) {
      return const {};
    }
    final starts = _parameterStarts(path, function);
    return {
      for (final parameter in parameterDeclarations(path, function))
        if (starts[offsetOf(path, parameter.start)]
            case (:final line, :final isOptional)
            // The server names the `x` of `this.x` a variable.
            when isOptional || parameter.type == 'parameter')
          if (markers.keepers(start: line, nameLine: parameter.start.line)
              case final keepers when keepers.isNotEmpty)
            parameter: keepers,
    };
  }

  /// Returns the line on which each parameter of [function] in [path] starts,
  /// with its doc comment and annotations, and whether it is optional, by the
  /// offset of every character that can start its name. The characters inside
  /// brackets are left out, such as those of a parameter in a function type.
  Map<int, ({int line, bool isOptional})> _parameterStarts(
    String path,
    Outline function,
  ) {
    final code = content(path);
    var list = function.element.range?.end.let((name) => offsetOf(path, name));
    if (list != null && code.startsWith('<', list)) {
      list = bracketsEnd(code, list);
    }
    if (list == null || !code.startsWith('(', list)) {
      return const {};
    }
    final end = bracketsEnd(code, list) ?? list;
    final starts = <int, ({int line, bool isOptional})>{};
    var isOptional = false;
    var isStart = true;
    var inDefaultValue = false;
    var line = 0;
    var i = list + 1;
    while ((i = skipCommentsAndWhitespace(code, i)) < end) {
      if (isStart) {
        line = _lineWithDocComment(path, i);
        inDefaultValue = false;
      }
      final char = code[i];
      inDefaultValue |= char == '=';
      final opensOptional = isStart && (char == '{' || char == '[');
      isOptional |= opensOptional;
      isStart = opensOptional || char == ',';
      starts[i] = (line: line, isOptional: isOptional);
      i = isStart ? i + 1 : _skipAt(code, i, inDefaultValue: inDefaultValue);
    }
    return starts;
  }

  /// The line of the code at [offset] in [path], or the first line of the doc
  /// comment above it.
  int _lineWithDocComment(String path, int offset) {
    var line = positionOf(path, offset).line;
    while (line > 0 && lines(path)[line - 1].trimLeft().startsWith('///')) {
      line--;
    }
    return line;
  }
}

/// The index just past the string or the brackets that open at [offset] in
/// [code], or past the character there. A `<` in a default value can be an
/// operator, as in `int a = 1 << 3`, so it opens nothing.
int _skipAt(String code, int offset, {required bool inDefaultValue}) {
  final brackets = inDefaultValue ? '([{' : '([{<';
  return stringLiteralEnd(code, offset) ??
      (brackets.contains(code[offset]) ? bracketsEnd(code, offset) : null) ??
      offset + 1;
}
