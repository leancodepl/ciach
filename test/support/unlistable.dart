/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

/// Runs [body] with the directory at [unlistable] failing to list. `chmod`
/// wouldn't do, because the superuser can list a directory without permissions.
T withUnlistable<T>(String unlistable, T Function() body) =>
    IOOverrides.runZoned(
      body,
      createDirectory: (path) => path == unlistable
          ? _UnlistableDirectory(path)
          : IOOverrides.runWithIOOverrides(() => .new(path), _NoOverrides()),
    );

final class _NoOverrides extends IOOverrides {}

final class _UnlistableDirectory implements Directory {
  _UnlistableDirectory(this.path);

  @override
  final String path;

  @override
  Uri get uri => .directory(path);

  @override
  String resolveSymbolicLinksSync() => path;

  @override
  Never listSync({bool recursive = false, bool followLinks = true}) =>
      throw FileSystemException('Directory listing failed', path);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
