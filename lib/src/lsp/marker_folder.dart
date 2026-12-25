/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' as lsp;

/// A temporary folder that the server analyzes during the whole session, first
/// alone and then next to the user's folder.
///
/// The server restarts the analysis of all its folders when it gets a new one,
/// and when it notices that a file such as a `package_config.json` changed.
/// Until it has the folders again, it finds no references to code that is
/// used, or only some of them, and reports no failure. It doesn't say that it
/// restarts, and when it reports that it is idle, it doesn't say which folders
/// it analyzed. So this folder has a file with an error, the marker: the server
/// reports that the marker has no errors when it restarts, and then reports the
/// error again.
final class MarkerFolder {
  MarkerFolder.create() {
    _marker.writeAsStringSync('}');
  }

  final _directory = Directory.systemTemp.createTempSync('ciach_root_');

  late final _marker = File(p.join(_directory.path, 'marker.dart'));

  /// Whether the server got the user's folder and has not restarted since then.
  bool _awaitsRestart = false;

  bool _isUserFolderAdded = false;

  /// Whether the server was idle after it analyzed the user's folder.
  bool _isAnalyzed = false;

  /// Whether the server analyzes the folders that it got last. Until then, an
  /// idle report can be about the folders that it had before.
  bool get isCurrent => _isCurrent;
  bool _isCurrent = false;

  Uri get uri => _directory.uri;

  Uri get marker => _marker.uri;

  /// Returns the change that adds [rootUri], the user's folder.
  lsp.DidChangeWorkspaceFoldersParams add(Uri rootUri) {
    _isUserFolderAdded = _awaitsRestart = true;
    _isCurrent = false;
    return .new(
      event: .new(
        added: [.new(uri: rootUri.toString(), name: 'root')],
        removed: const [],
      ),
    );
  }

  /// Whether [uri] is the marker.
  bool isMarker(String uri) =>
      p.equals(Uri.parse(uri).toFilePath(), _marker.path);

  /// Notes the [diagnostics] that the server reports for the marker. Returns
  /// whether they show that the server restarted the finished analysis of the
  /// user's folder.
  bool restartedWith(List<lsp.Diagnostic> diagnostics) {
    if (diagnostics.isEmpty) {
      _awaitsRestart = false;
      _isCurrent = false;
      return _isAnalyzed;
    }
    _isCurrent = !_awaitsRestart;
    return false;
  }

  /// Notes that the server is idle while [isCurrent].
  void noteIdle() => _isAnalyzed = _isUserFolderAdded;

  void delete() {
    try {
      _directory.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS cleans up the temp directory later.
    }
  }
}
