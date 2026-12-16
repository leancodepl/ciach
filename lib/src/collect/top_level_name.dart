/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// The name of a top-level declaration, such as a type, a function or a
/// variable. Two private names are equal only when the same library declares
/// both; two public names are equal whenever their text is.
final class TopLevelName {
  const TopLevelName(this.name, {this.library});

  final String name;

  /// The path of the library that declares a private [name]; `null` for a
  /// public one.
  final String? library;

  @override
  bool operator ==(Object other) =>
      other is TopLevelName && other.name == name && other.library == library;

  @override
  int get hashCode => Object.hash(name, library);
}
