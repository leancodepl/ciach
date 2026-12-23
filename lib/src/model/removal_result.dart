/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// What `removeDeclarations` did, and what it touched.
library;

/// A file `--remove` deleted, and the files unlinked from it. Root-relative
/// `/`-paths.
typedef DeletedFile = ({String filePath, List<String> unlinkedFrom});

/// An empty file that `--remove` kept because the files in `namedIn`, outside
/// the scanned package, have a directive that names it. `filePath` is relative
/// to the root, `namedIn` to the analysis root, both with `/`.
typedef KeptFile = ({String filePath, List<String> namedIn});

/// A `//` comment that `--remove` kept although it sat directly above removed
/// code: its file, relative to the root and with `/`, and its one-based line
/// in the rewritten file.
typedef LeftComment = ({String filePath, int line});

/// What `removeDeclarations` did.
class RemovalResult {
  const RemovalResult({
    required this.filesChanged,
    required this.deletedFiles,
    this.keptFiles = const [],
    this.leftComments = const [],
  });

  /// Files declarations were removed from, deleted ones included.
  final int filesChanged;

  final List<DeletedFile> deletedFiles;

  /// The empty files that a file outside the scanned package names.
  final List<KeptFile> keptFiles;

  /// The `//` comments kept directly above removed code, which may have been
  /// about it. Sorted by file, then line.
  final List<LeftComment> leftComments;
}
