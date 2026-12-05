/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// The name of a top-level declaration, such as a type, a function or a
/// variable, as code names it. A private name belongs to the library that
/// declares it, so two libraries can each declare `_State`.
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
