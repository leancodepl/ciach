/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/util/extensions.dart';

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

/// The decoded content of the JSON file at [path], or `null` when it can't be
/// read or parsed.
Object? readJson(String path) {
  try {
    return readSource(path)?.let(jsonDecode);
  } on FormatException {
    return null;
  }
}
