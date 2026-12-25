/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/lsp/custom_method.dart';
import 'package:ciach/src/lsp/dart_executable.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/logged_errors.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/lsp/start_folder.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/version.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' as lsp;
import 'package:pub_semver/pub_semver.dart';
import 'package:stream_channel/stream_channel.dart';

/// Wire method name for the Dart analysis server's non-standard analysis-status
/// notification. It is not part of the LSP spec, so it is handled as a custom
/// notification.
const _analyzerStatusMethod = r'$/analyzerStatus';

/// Sent for every open file once `initializationOptions.outline` is set.
const _publishOutlineMethod = 'dart/textDocument/publishOutline';

/// The Dart-specific "go to super" request.
const _superMethod = 'dart/textDocument/super';

final _log = Logger('ciach.lsp');

/// A session with the Dart analysis server, spoken over LSP via `pro_lsp`.
///
/// `pro_lsp` handles JSON-RPC framing, request/response correlation, the typed
/// wire models, and the LSP lifecycle. This class adds the pieces `pro_lsp`
/// does not: spawning the server process, waiting for the Dart-specific
/// `$/analyzerStatus` idle signal, and shutting the process down cleanly.
class LspClient {
  LspClient._(this.dartExecutable, this._process, this._client);

  /// The `dart` the server was launched with.
  final String dartExecutable;

  final Process _process;
  final lsp.LspClient _client;

  /// How long an idle server may take to answer a request.
  Duration requestTimeout = const .new(minutes: 1);

  final _exited = Completer<void>();

  /// Set when the server dies outside [dispose].
  AnalysisServerExitedException? _exitError;

  /// Completers waiting for the server to become idle.
  final _idleWaiters = <Completer<void>>[];

  /// True from when [initialize] gives the server a folder until the marker in
  /// [_startFolder] shows that the server analyzes that folder. An idle report
  /// in between can be about another folder, so it doesn't end the wait.
  bool _awaitingAnalysis = false;

  /// Whether the last `$/analyzerStatus` said that the server is analyzing.
  bool _analyzing = false;

  /// Set when [initialize] gets analysis options. [dispose] deletes it.
  StartFolder? _startFolder;

  final _outlines = <String, Outline>{};

  /// The answers of [documentSymbol], by URI, until the document is opened
  /// or changed again.
  final _documentSymbols = <String, Future<List<lsp.DocumentSymbol>>>{};

  /// The answers of [allSupertypes], by the file and the position of the
  /// type's name, until a document is opened or changed.
  final _allSupertypes =
      <(String, lsp.Position), Future<Set<lsp.TypeHierarchyItem>>>{};

  final _outlineWaiters = <String, Completer<Outline>>{};

  final _diagnostics = <String, List<lsp.Diagnostic>>{};

  /// The version of each open document, raised by every [didChange].
  final _versions = <String, int>{};

  /// The files that [initialize] sent with content that isn't on disk.
  final _editedUris = <String>{};

  /// The document that [didChange] changed last.
  Uri? _lastChanged;

  final _loggedErrors = LoggedErrors();

  final _stderrBuffer = StringBuffer();
  bool _shuttingDown = false;

  /// The legend for `semanticTokens` responses. Empty until [initialize].
  SemanticTokensLegend _semanticTokensLegend = .empty;

  Version? _serverVersion;

  /// Everything the server wrote to stderr (useful when things go wrong).
  String get stderr => _stderrBuffer.toString();

  /// The Dart SDK version that the server reports, such as `3.14.2`. `null`
  /// until [initialize], and when the server reports none or one that isn't
  /// a semantic version.
  Version? get serverVersion => _serverVersion;

  /// Spawns `<dart> language-server --protocol=lsp` and wires up the client.
  ///
  /// [dartExecutable] defaults to [findDartExecutable], which throws a
  /// [DartSdkNotFoundException] when there is no SDK to be found.
  static Future<LspClient> start({String? dartExecutable}) async {
    final executable = findDartExecutable(explicit: dartExecutable);
    final process = await Process.start(executable, [
      // With analytics on, the server takes 2 to 3 seconds to exit, because it
      // sends them first.
      '--suppress-analytics',
      'language-server',
      '--protocol=lsp',
      '--client-id=ciach',
      '--client-version=$ciachVersion',
    ], runInShell: executableNeedsShell(executable));
    _log.fine('Started `$executable language-server` (pid ${process.pid}).');

    final channel = StreamChannel<List<int>>(process.stdout, process.stdin);
    final client = lsp.LspClient.fromChannel(channel);
    final wrapper = LspClient._(executable, process, client);

    final stderrDrained = process.stderr
        .transform(utf8.decoder)
        .listen(wrapper._stderrBuffer.write, onError: (_) {})
        .asFuture<void>()
        .ignoringErrors();
    // A dead server's stdin fails with a broken pipe; the exit report covers it.
    process.stdin.done.ignore();
    unawaited(wrapper._reportExit(stderrDrained));

    // Register before the handshake so no status notification is missed. The
    // Dart server only emits `$/analyzerStatus` after `initialized`, by which
    // point the connection state permits custom notifications.
    client.connection.registerCustomNotificationHandler(
      const CustomMethod(_analyzerStatusMethod),
      (params, context) async => wrapper._onAnalyzerStatus(params),
    );
    client.connection.registerCustomNotificationHandler(
      const CustomMethod(_publishOutlineMethod),
      (params, context) async => wrapper._onPublishOutline(params),
    );
    client.textDocument.onPublishDiagnostics(
      (params, context) async => wrapper._onPublishDiagnostics(params),
    );
    client.window.onLogMessage((params, context) async {
      if (params.type == .error) {
        wrapper._loggedErrors.add(params.message);
      }
    });

    return wrapper;
  }

  /// Performs the `initialize` / `initialized` handshake for [rootUri].
  ///
  /// [unsavedEdits] maps a path to the content the server uses instead of the
  /// file on disk, for this session only; [ensureOpen] keeps that content. The
  /// server reads analysis options and package configs when it sets up a
  /// folder. So with [unsavedEdits], the server starts in a [StartFolder], gets
  /// the new content, and only then gets [rootUri].
  Future<void> initialize(
    Uri rootUri, {
    Map<String, String> unsavedEdits = const {},
  }) async {
    final startFolder = unsavedEdits.isEmpty ? null : _startFolder = .create();
    _awaitingAnalysis = startFolder != null;
    final startUri = (startFolder?.uri ?? rootUri).toString();
    final result = await _guard(
      lsp.RequestMethod.initialize.value,
      () => _client.start(
        clientInfo: const .new(name: 'ciach', version: ciachVersion),
        rootUri: startUri,
        workspaceFolders: [.new(uri: startUri, name: 'root')],
        initializationOptions: const {'outline': true},
        // Hierarchical document symbols yield nested `DocumentSymbol[]` rather
        // than flat `SymbolInformation`; semantic tokens make the server send its
        // legend. `workDoneProgress` is left unset so progress arrives via
        // `$/analyzerStatus`.
        capabilities: const .new(
          textDocument: .new(
            documentSymbol: .new(hierarchicalDocumentSymbolSupport: true),
            semanticTokens: .new(
              requests: .new(full: .bool(true)),
              tokenTypes: [],
              tokenModifiers: [],
              formats: [.relative],
            ),
          ),
        ),
      ),
    );
    _semanticTokensLegend = .fromCapabilities(result.capabilities.toJson());
    _serverVersion = result.serverInfo?.version?.let(_parsedVersion);
    if (startFolder == null) {
      return;
    }
    for (final MapEntry(key: path, value: text) in unsavedEdits.entries) {
      final uri = File(path).uri.toString();
      _editedUris.add(uri);
      _client.server.textDocument.didOpen(
        .new(
          textDocument: .new(
            uri: uri,
            languageId: path.endsWith('.dart') ? .dart : .yAML,
            version: 1,
            text: text,
          ),
        ),
      );
    }
    await waitForAnalysisComplete();
    _awaitingAnalysis = true;
    _client.server.workspace.didChangeWorkspaceFolders(
      startFolder.replaceWith(rootUri),
    );
  }

  /// Runs [request]. Throws [AnalysisServerExitedException] if the server
  /// died, [UnansweredRequestException] if it never answered, else
  /// [LspRequestException], filled in from the exception the server logs
  /// separately from its bare error response.
  ///
  /// The server rejects a request when a file changes before it has the answer.
  /// Such a request is sent again up to [retries] times, once the server is
  /// idle.
  Future<T> _guard<T>(
    String method,
    Future<T> Function() request, {
    int retries = 10,
  }) async {
    try {
      return await _answer(method, request());
    } on UnansweredRequestException {
      rethrow;
    } on Object catch (e, st) {
      if (_shuttingDown) {
        rethrow;
      }
      if (e case lsp.LspException(
        code: lsp.LspErrorCodes.contentModified,
      ) when retries > 0) {
        if (_analyzing) {
          await waitForAnalysisComplete();
        }
        return await _guard(method, request, retries: retries - 1);
      }
      if (e is! lsp.LspException) {
        await _exited.future.timeout(const .new(seconds: 1)).ignoringErrors();
      }
      if (_exitError case final error?) {
        throw error;
      }
      final failure = switch (e) {
        lsp.LspException(code: lsp.LspErrorCodes.unknownErrorCode) =>
          (await _loggedErrors.take(e.message))?.let(
                (logged) => LspRequestException.fromLog(method, logged),
              ) ??
              LspRequestException(method, e.message),
        lsp.LspException() => LspRequestException(
          method,
          '${e.message} (error ${e.code})',
        ),
        _ => LspRequestException(method, '$e'),
      };
      Error.throwWithStackTrace(failure, st);
    }
  }

  /// Returns the [answer] to a request. Throws [UnansweredRequestException]
  /// when the server takes longer than [requestTimeout], without the time that
  /// it spends analyzing.
  ///
  /// The time is counted in steps. While ciach is too busy to read the answer,
  /// no step ends, so a long computation counts as one step at most.
  Future<T> _answer<T>(String method, Future<T> answer) async {
    const steps = 60;
    var idleSteps = 0;
    while (true) {
      try {
        return await answer.timeout(requestTimeout ~/ steps);
      } on TimeoutException {
        if (!_analyzing && ++idleSteps == steps) {
          throw UnansweredRequestException(method, requestTimeout);
        }
      }
    }
  }

  void _onAnalyzerStatus(Object? params) {
    _analyzing = params is Map && params['isAnalyzing'] == true;
    if (!_analyzing && !_awaitingAnalysis) {
      final waiters = List.of(_idleWaiters);
      _idleWaiters.clear();
      for (final waiter in waiters) {
        if (!waiter.isCompleted) {
          waiter.complete();
        }
      }
    }
  }

  void _onPublishDiagnostics(lsp.PublishDiagnosticsParams params) {
    if (_startFolder case final folder? when folder.isMarker(params.uri)) {
      _awaitingAnalysis &= !folder.showsCurrentFolder(params.diagnostics);
    } else {
      _diagnostics[params.uri] = params.diagnostics;
    }
  }

  /// Reports an exit of the server that ciach didn't ask for as an error.
  Future<void> _reportExit(Future<void> stderrDrained) async {
    final code = await _process.exitCode;
    // Can land before the last of stderr does.
    await stderrDrained;
    if (_shuttingDown) {
      _log.fine('The analysis server exited with code $code.');
    } else {
      final error = AnalysisServerExitedException(
        executable: dartExecutable,
        exitCode: code,
        stderr: stderr.trim(),
      );
      _exitError = error;
      _failIdleWaiters(error);
    }
    _exited.complete();
  }

  void _failIdleWaiters(Object error) {
    final waiters = [..._idleWaiters, ..._outlineWaiters.values];
    _idleWaiters.clear();
    _outlineWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(error);
      }
    }
  }

  void _onPublishOutline(Object? params) {
    if (params case {
      'uri': final String uri,
      'outline': final Map<String, Object?> json,
    }) {
      final outline = Outline.fromJson(json);
      _outlines[uri] = outline;
      _outlineWaiters.remove(uri)?.complete(outline);
    }
  }

  /// The outline of [uri] if the server has already sent it.
  Outline? cachedOutline(Uri uri) => _outlines[uri.toString()];

  /// The outline of [uri]. Throws [LspRequestException] after [timeout].
  Future<Outline> outline(
    Uri uri, {
    Duration timeout = const .new(minutes: 2),
  }) async {
    final key = uri.toString();
    if (_outlines[key] case final outline?) {
      return outline;
    }
    if (_exitError case final error?) {
      throw error;
    }
    final completer = _outlineWaiters.putIfAbsent(key, Completer<Outline>.new);
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _outlineWaiters.remove(key);
      throw LspRequestException(
        _publishOutlineMethod,
        'no outline arrived within ${timeout.inSeconds}s',
      );
    }
  }

  /// Completes once the server has finished a background analysis pass.
  ///
  /// Resolves on the next `$/analyzerStatus { isAnalyzing: false }`. A generous
  /// [timeout] guards against ever hanging if the server never reports idle.
  Future<void> waitForAnalysisComplete({
    Duration timeout = const .new(minutes: 10),
  }) {
    final completer = Completer<void>();
    _idleWaiters.add(completer);
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        _idleWaiters.remove(completer);
        completer.complete();
      }
    });
    return completer.future.whenComplete(timer.cancel);
  }

  /// The diagnostics that the server last published, keyed by document URI.
  Map<String, List<lsp.Diagnostic>> get diagnostics =>
      UnmodifiableMapView(_diagnostics);

  /// Completes once the server has analyzed every change sent with
  /// [didChange]. The server answers the `hover` request only after it starts
  /// that analysis, so after the answer, waiting until it is idle is enough.
  Future<void> waitForChangesAnalyzed() async {
    if (_lastChanged case final changed?) {
      await hover(changed, const .new(line: 0, character: 0));
    }
    if (_analyzing) {
      await waitForAnalysisComplete();
    }
  }

  /// Notifies the server that [uri] is open with the given [text].
  void didOpen(Uri uri, String text) {
    _versions[uri.toString()] = 1;
    _forgetAnswersAbout(uri);
    _client.server.textDocument.didOpen(
      .new(
        textDocument: .new(
          uri: uri.toString(),
          languageId: .dart,
          version: 1,
          text: text,
        ),
      ),
    );
  }

  /// Closes every open document, and returns their URIs. The server still
  /// analyzes them and publishes their diagnostics.
  List<Uri> closeAll() {
    final uris = [for (final key in _versions.keys) Uri.parse(key)];
    for (final uri in uris) {
      _client.server.textDocument.didClose(
        .new(textDocument: .new(uri: uri.toString())),
      );
    }
    _versions.clear();
    return uris;
  }

  /// Forgets the cached answers that the content of [uri] can change.
  void _forgetAnswersAbout(Uri uri) {
    _documentSymbols.remove(uri.toString());
    _allSupertypes.clear();
  }

  /// Opens [uri] with [text], unless it is open already.
  void ensureOpen(Uri uri, String text) {
    final key = uri.toString();
    if (!_versions.containsKey(key) && !_editedUris.contains(key)) {
      didOpen(uri, text);
    }
  }

  /// Replaces the content of the document [uri] with [text], for this session
  /// only; the file on disk doesn't change. A document that isn't open, such
  /// as a file that the scan skips, is opened with [text].
  void didChange(Uri uri, String text) {
    final key = uri.toString();
    _lastChanged = uri;
    _forgetAnswersAbout(uri);
    if (!_versions.containsKey(key)) {
      didOpen(uri, text);
      return;
    }
    // The server publishes the outline of the new content.
    _outlines.remove(key);
    _client.server.textDocument.didChange(
      .new(
        textDocument: .new(
          uri: key,
          version: _versions.update(key, (version) => version + 1),
        ),
        contentChanges: [
          .textDocumentContentChangeWholeDocument(.new(text: text)),
        ],
      ),
    );
  }

  /// Returns the hierarchical document symbols for [uri].
  ///
  /// Hierarchical support is advertised in [initialize], so this is always the
  /// `DocumentSymbol[]` variant (never flat `SymbolInformation`).
  /// Each document's symbols are requested once, until [didOpen] or
  /// [didChange] gives it new content.
  Future<List<lsp.DocumentSymbol>> documentSymbol(Uri uri) =>
      _documentSymbols[uri.toString()] ??= _requestDocumentSymbol(uri);

  Future<List<lsp.DocumentSymbol>> _requestDocumentSymbol(Uri uri) async {
    final key = uri.toString();
    try {
      final result = await _guard(
        lsp.RequestMethod.documentSymbol.value,
        () => _client.server.textDocument.documentSymbol(
          .new(textDocument: .new(uri: key)),
        ),
      );
      if (result.isNull) {
        return const [];
      }
      return result.asDocumentSymbolList ?? const [];
    } on LspRequestException {
      // A failed request is sent again the next time.
      _documentSymbols.remove(key)?.ignore();
      rethrow;
    }
  }

  /// Returns all references to the symbol at [position] within [uri], without
  /// its declaration, so an empty result means "never referenced".
  Future<List<lsp.Location>> references(Uri uri, lsp.Position position) async {
    final result = await _guard(
      lsp.RequestMethod.references.value,
      () => _client.server.textDocument.references(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: position,
          context: const .new(includeDeclaration: false),
        ),
      ),
    );
    return result ?? const [];
  }

  /// Resolves the declaration(s) the symbol at [position] in [uri] points to,
  /// via `textDocument/definition` (forward resolution).
  Future<List<lsp.Location>> definition(Uri uri, lsp.Position position) async {
    final result = await _guard(
      lsp.RequestMethod.definition.value,
      () => _client.server.textDocument.definition(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: position,
        ),
      ),
    );
    return _locationsOf(result.asDefinition);
  }

  /// The declaration of the static type of the expression at [at] in [uri],
  /// via `textDocument/typeDefinition`. Empty when the server doesn't find one,
  /// as after a call such as `f()`.
  Future<List<lsp.Location>> typeDefinition(Uri uri, lsp.Position at) async {
    final result = await _guard(
      lsp.RequestMethod.typeDefinition.value,
      () => _client.server.textDocument.typeDefinition(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: at,
        ),
      ),
    );
    return _locationsOf(result.asDefinition);
  }

  static List<lsp.Location> _locationsOf(lsp.Definition? definition) =>
      definition?.asLocationList ?? [?definition?.asLocation];

  /// The hover text at [position] in [uri]: the element's signature as the
  /// analyzer resolved it, then its docs. `null` when there is none.
  Future<String?> hover(Uri uri, lsp.Position position) async {
    final result = await _guard(
      lsp.RequestMethod.hover.value,
      () => _client.server.textDocument.hover(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: position,
        ),
      ),
    );
    return switch (result?.contents.toJson()) {
      {'value': final String value} => value,
      Map() || null => null,
      final contents => '$contents',
    };
  }

  /// The semantic tokens of [uri], with each token's text taken from [lines].
  Future<List<SemanticToken>> semanticTokens(
    Uri uri,
    List<String> lines,
  ) async {
    final result = await _guard(
      lsp.RequestMethod.full.value,
      () => _client.server.textDocument.semanticTokensFull(
        .new(textDocument: .new(uri: uri.toString())),
      ),
    );
    return decodeSemanticTokens(
      result?.data ?? const [],
      _semanticTokensLegend,
      lines,
    );
  }

  /// The superclass, super constructor or overridden member of the element at
  /// [position] in [uri]. `null` when there is none.
  Future<lsp.Location?> superOf(Uri uri, lsp.Position position) async {
    final result = await _guard(
      _superMethod,
      () => _client.connection.sendCustomRequest(
        _superMethod,
        lsp.TextDocumentPositionParams(
          textDocument: .new(uri: uri.toString()),
          position: position,
        ).toJson(),
      ),
    );
    return switch (result) {
      final Map<String, Object?> json => .fromJson(json),
      _ => null,
    };
  }

  /// The type at [position] in [uri], via `textDocument/prepareTypeHierarchy`.
  /// At a constructor call this is the class that the constructor creates.
  /// Empty when there is no type at [position].
  Future<List<lsp.TypeHierarchyItem>> typeHierarchyItems(
    Uri uri,
    lsp.Position position,
  ) async {
    final result = await _guard(
      lsp.RequestMethod.prepareTypeHierarchy.value,
      () => _client.server.textDocument.prepareTypeHierarchy(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: position,
        ),
      ),
    );
    return result ?? const [];
  }

  /// The direct supertypes of [item]: its superclass, mixins, interfaces and
  /// `on` types, via `typeHierarchy/supertypes`.
  Future<List<lsp.TypeHierarchyItem>> supertypes(
    lsp.TypeHierarchyItem item,
  ) async {
    final result = await _guard(
      lsp.RequestMethod.supertypes.value,
      () => _client.server.typeHierarchy.supertypes(.new(item: item)),
    );
    return result ?? const [];
  }

  /// The direct subtypes of [item], via `typeHierarchy/subtypes`.
  Future<List<lsp.TypeHierarchyItem>> subtypes(
    lsp.TypeHierarchyItem item,
  ) async {
    final result = await _guard(
      lsp.RequestMethod.subtypes.value,
      () => _client.server.typeHierarchy.subtypes(.new(item: item)),
    );
    return result ?? const [];
  }

  /// Returns every supertype of [item], the direct and the indirect ones.
  /// They are requested once for each type, until [didOpen] or [didChange]
  /// gives a document new content.
  Future<Set<lsp.TypeHierarchyItem>> allSupertypes(
    lsp.TypeHierarchyItem item,
  ) => _allSupertypes[(item.uri, item.selectionRange.start)] ??=
      _requestAllSupertypes(item);

  Future<Set<lsp.TypeHierarchyItem>> _requestAllSupertypes(
    lsp.TypeHierarchyItem item,
  ) async {
    final direct = await supertypes(item);
    final indirect = await Future.wait(direct.map(allSupertypes));
    return {...direct, ...indirect.flattened};
  }

  /// The members that override the member at [position] in [uri], via
  /// `textDocument/implementation`. Empty when nothing overrides it.
  Future<List<lsp.Location>> implementations(
    Uri uri,
    lsp.Position position,
  ) async {
    final result = await _guard(
      lsp.RequestMethod.implementation.value,
      () => _client.server.textDocument.implementation(
        .new(
          textDocument: .new(uri: uri.toString()),
          position: position,
        ),
      ),
    );
    return _locationsOf(result.asDefinition);
  }

  /// The syntax nodes enclosing each of [positions] in [uri], innermost first.
  /// `null` where the server has no answer.
  Future<List<lsp.SelectionRange?>> selectionRanges(
    Uri uri,
    List<lsp.Position> positions,
  ) async {
    if (positions.isEmpty) {
      return const [];
    }
    final result = await _guard(
      lsp.RequestMethod.selectionRange.value,
      () => _client.server.textDocument.selectionRange(
        .new(
          textDocument: .new(uri: uri.toString()),
          positions: positions,
        ),
      ),
    );
    if (result == null || result.length != positions.length) {
      return .filled(positions.length, null);
    }
    return result;
  }

  /// Gracefully shuts the server down and terminates the process.
  Future<void> dispose() async {
    _shuttingDown = true;
    try {
      await _client.server.general.shutdown(timeout: const .new(seconds: 5));
      _client.server.general.exit();
    } on Object {
      // Best effort — fall through to closing and killing the process.
    }
    await _client.close().ignoringErrors();
    try {
      await _process.exitCode.timeout(const .new(seconds: 5));
    } on TimeoutException {
      _process.kill(.sigkill);
    }
    _startFolder?.delete();
  }
}

/// Returns [version] parsed, or `null` when it isn't a semantic version, such
/// as `3.14`.
Version? _parsedVersion(String version) {
  try {
    return .parse(version);
  } on FormatException {
    return null;
  }
}
