/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' as lsp;

/// The temporary folder that the server starts in, before it gets the user's
/// folder.
///
/// When the server reports that it is idle, it doesn't say which folder it
/// analyzed. So this folder has a file with an error, the marker. The server
/// reports the error when it analyzes this folder, and reports that the marker
/// has no errors when it drops this folder for the user's one.
final class StartFolder {
  StartFolder.create() {
    _marker.writeAsStringSync('}');
  }

  final _directory = Directory.systemTemp.createTempSync('ciach_root_');

  late final _marker = File(p.join(_directory.path, 'marker.dart'));

  bool _isReplaced = false;

  Uri get uri => _directory.uri;

  /// Returns the change that replaces this folder with [rootUri].
  lsp.DidChangeWorkspaceFoldersParams replaceWith(Uri rootUri) {
    _isReplaced = true;
    return .new(
      event: .new(
        added: [.new(uri: rootUri.toString(), name: 'root')],
        removed: [.new(uri: uri.toString(), name: 'root')],
      ),
    );
  }

  /// Whether [uri] is the marker.
  bool isMarker(String uri) =>
      p.equals(Uri.parse(uri).toFilePath(), _marker.path);

  /// Whether [diagnostics] of the marker show that the server analyzes this
  /// folder or, after [replaceWith], the folder that replaced it.
  bool showsCurrentFolder(List<lsp.Diagnostic> diagnostics) =>
      diagnostics.isEmpty == _isReplaced;

  void delete() {
    try {
      _directory.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS cleans up the temp directory later.
    }
  }
}
