/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;

/// The text of the file at [path]; `null` when it cannot be read, after
/// passing the exception to [onUnreadable].
String? readSource(
  String path, {
  void Function(FileSystemException)? onUnreadable,
}) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException catch (e) {
    onUnreadable?.call(e);
    return null;
  }
}

/// Returns the text of the file at [path], or `null` when it can't be read. A
/// file that isn't UTF-8, such as a binary one, is read as Latin-1, which keeps
/// its ASCII text.
String? readText(String path) {
  final Uint8List bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } on FileSystemException {
    return null;
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Whether [dir] is the root of a git repository. Its `.git` is a file in a
/// submodule or a worktree, and a directory in a plain clone.
bool isRepositoryRoot(String dir) =>
    FileSystemEntity.typeSync(p.join(dir, '.git')) != .notFound;

/// The decoded content of the JSON file at [path], or `null` when it can't be
/// read or parsed.
Object? readJson(String path) {
  try {
    return readSource(path)?.let(jsonDecode);
  } on FormatException {
    return null;
  }
}
