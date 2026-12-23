/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/settler.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Reports the fields and parameters that live code names but whose values it
/// doesn't use, once the unused declarations are settled.
final class UnusedValues {
  UnusedValues({
    required FinderOptions options,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required Verdict verdict,
    required ConditionalImports conditionalImports,
  }) : _options = options,
       _sources = sources,
       _fields = .new(
         sources: sources,
         fetch: fetch,
         verdict: verdict,
         conditionalImports: conditionalImports,
         concurrency: options.concurrency,
       ),
       _parameters = .new(
         sources: sources,
         fetch: fetch,
         conditionalImports: conditionalImports,
         concurrency: options.concurrency,
       );

  final FinderOptions _options;
  final SourceIndex _sources;
  final NeverReadFields _fields;
  final UnusedParameters _parameters;

  /// See [UnusedParameters.reportsParametersOf].
  bool reportsParametersOf(Candidate candidate) =>
      _parameters.reportsParametersOf(candidate);

  /// Returns the findings for the fields among [candidates] that code sets but
  /// never reads, and for the parameters of [parameterOwners] that the bodies
  /// never read or that no call passes. What [settled] reports is left out.
  ///
  /// [probed] are the candidates whose references in [refsByCandidate] may be
  /// incomplete.
  Future<List<UnusedDeclaration>> findings(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate,
    List<Candidate> parameterOwners,
    Settled settled, {
    required Set<Candidate> probed,
    required Set<String> scannedPaths,
    required String rootPath,
    required String analysisRoot,
  }) async {
    final dynamicUses = DynamicUses(
      client: client,
      sources: _sources,
      analysisRoot: analysisRoot,
      concurrency: _options.concurrency,
    );
    final fields = await _fields.among(
      client,
      candidates,
      refsByCandidate,
      reported: [...settled.unused, ...settled.docOnly, ...settled.testOnly],
      deadSpans: _options.transitive ? .of(settled.unused, rootPath) : .empty,
      probed: probed,
      dynamicUses: dynamicUses,
      rootPath: rootPath,
    );
    final fieldFindings = [for (final field in fields) field.finding];
    return [
      ...fieldFindings,
      ...await _parameters.findings(
        client,
        parameterOwners,
        [...settled.unused, ...settled.docOnly, ...fieldFindings],
        rootPath,
        dynamicUses: dynamicUses,
        scannedPaths: scannedPaths,
        neverReadFieldSetters: {for (final field in fields) ...field.setters},
      ),
    ];
  }
}
