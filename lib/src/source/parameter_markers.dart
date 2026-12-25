/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';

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
    return {
      if (parameterListOf(path, function) case (:final parameters, list: _))
        for (final parameter in parameters)
          if (parameter.kind == .plain ||
              parameter.kind == .field && parameter.isOptional)
            if (markers.keepers(
                  start: parameter.startLine,
                  nameLine: parameter.name.line,
                )
                case final keepers when keepers.isNotEmpty)
              parameter.name: keepers,
    };
  }
}
