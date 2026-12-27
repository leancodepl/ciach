/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

/// Returns the library that [node], a resolved node, is in. It gives the type
/// system and the types of `dart:core`.
LibraryElement libraryOf(AstNode node) =>
    (node.root as CompilationUnit).declaredFragment!.element;
