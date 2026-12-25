/*
 * AI-Provenance:
 *   harness: Claude Code
 */

part of 'entry_points.dart';

/// A rule that keeps the fields of the classes that extend `Struct` or
/// `Union` from `dart:ffi`. The fields define the memory layout that native
/// code uses, so removing one moves the others.
final class StructFieldsEntryPoint extends EntryPoint {
  StructFieldsEntryPoint({super.files = const []}) : super._();

  /// `null`, so that an unused struct is removed as a whole.
  @override
  String? get reason => null;

  @override
  KeptMembers get members =>
      const .new(.structFields, 'part of the memory layout of an FFI struct');

  @override
  Set<ServerLookup> get lookups => const {.structs};

  @override
  bool _selects(ResolvedDeclaration declaration) => declaration.isStruct;

  @override
  StructFieldsEntryPoint _withFiles(List<String> files) => .new(files: files);

  @override
  String get label => 'fields of FFI structs';
}
