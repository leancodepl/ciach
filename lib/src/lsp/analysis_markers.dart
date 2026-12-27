/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' as lsp;

/// Two files with an error, the markers, that show which folder the server
/// analyzes, and whether it restarted the analysis.
///
/// When the server reports that it is idle, it doesn't say which folder it
/// analyzed. So the server starts in a temporary folder with the first marker.
/// It reports the error when it analyzes that folder, and reports that the
/// marker has no errors when it drops that folder for the user's one.
///
/// The server restarts the analysis when it notices that a file such as a
/// `package_config.json` changed. Until it is done, it finds no references to
/// code that is used, or only some of them, and reports no failure. It doesn't
/// say that it restarts, but it reports that no file has errors anymore. So
/// the user's folder gets the second marker, as an unsaved file.
///
/// The user's folder has to be the only one. The server analyzes a file in a
/// dot directory as part of the folder with the longest path.
final class AnalysisMarkers {
  AnalysisMarkers.create() {
    _startMarker.writeAsStringSync(content);
  }

  /// The content of a marker, which is a syntax error.
  static const content = '}';

  final _startFolder = Directory.systemTemp.createTempSync('ciach_marker_');

  late final _startMarker = File(p.join(_startFolder.path, 'marker.dart'));

  /// The marker in the user's folder. Set by [addTo].
  File? _userMarker;
  Uri get userMarker => _userMarker!.uri;

  bool _isStartFolderReplaced = false;

  /// Whether the server dropped the temporary folder for the user's one.
  bool _isStartFolderDropped = false;

  /// Whether the server was idle after it analyzed the user's folder.
  bool _isUserFolderAnalyzed = false;

  /// Whether the server analyzes the folder that it got last. Until then, an
  /// idle report can be about the folder that it had before.
  bool get isCurrent => _isCurrent;
  bool _isCurrent = false;

  Uri get startUri => _startFolder.uri;

  /// Returns the file that the server gets, unsaved, as the marker in [root],
  /// the user's folder. Its name is that of the temporary folder, which no
  /// other file has.
  File addTo(Uri root) => _userMarker = .new(
    p.join(root.toFilePath(), '${p.basename(_startFolder.path)}.dart'),
  );

  /// Returns the change that replaces the temporary folder with [root].
  lsp.DidChangeWorkspaceFoldersParams replaceStartFolderWith(Uri root) {
    _isStartFolderReplaced = true;
    _isCurrent = false;
    return .new(
      event: .new(
        added: [.new(uri: root.toString(), name: 'root')],
        removed: [.new(uri: startUri.toString(), name: 'root')],
      ),
    );
  }

  /// Whether [uri] is one of the markers.
  bool isMarker(String uri) => _isAt(uri, _startMarker) || _isUserMarker(uri);

  bool _isUserMarker(String uri) =>
      _userMarker != null && _isAt(uri, _userMarker!);

  static bool _isAt(String uri, File file) =>
      p.equals(Uri.parse(uri).toFilePath(), file.path);

  /// Notes the [diagnostics] that the server reports for the marker at [uri].
  /// Returns whether they show that the server restarted the finished analysis
  /// of the user's folder.
  bool restartedWith(String uri, List<lsp.Diagnostic> diagnostics) {
    final hasError = diagnostics.isNotEmpty;
    if (!_isUserMarker(uri)) {
      _isCurrent = hasError != _isStartFolderReplaced;
      _isStartFolderDropped = _isStartFolderReplaced && !hasError;
      return false;
    }
    _isCurrent = _isStartFolderDropped && hasError;
    return _isUserFolderAnalyzed && !hasError;
  }

  /// Notes that the server is idle while [isCurrent].
  void noteIdle() => _isUserFolderAnalyzed = _isStartFolderDropped;

  void delete() {
    try {
      _startFolder.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS cleans up the temp directory later.
    }
  }
}
