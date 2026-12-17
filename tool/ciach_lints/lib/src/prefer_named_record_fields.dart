/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

/// Flags a record type with positional fields that a function, method or
/// getter declares as its return type, also as the element type of an
/// `Iterable`, `List`, `Set`, `Stream` or `Future`: `(int, int) f()` and
/// `Iterable<(int, int)> f() sync*`. A method that overrides another one
/// isn't flagged, because it keeps the return type of the method that it
/// overrides.
class PreferNamedRecordFields() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_named_record_fields',
    'The returned record has positional fields.',
    correctionMessage: 'Try giving each field of the record a name.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry
      ..addFunctionDeclaration(this, visitor)
      ..addMethodDeclaration(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitFunctionDeclaration(FunctionDeclaration node) =>
      _check(node.returnType);

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (!_overrides(node)) {
      _check(node.returnType);
    }
  }

  void _check(TypeAnnotation? returnType) {
    if (_positionalRecord(returnType) case final record?) {
      rule.reportAtNode(record);
    }
  }
}

/// Returns [type] when it is a record type with positional fields, its
/// element type when [type] is an `Iterable`, `List`, `Set`, `Stream` or
/// `Future` of such a record, and `null` otherwise. For
/// `Future<List<(int, int)>>`, it returns the `(int, int)`.
RecordTypeAnnotation? _positionalRecord(TypeAnnotation? type) => switch (type) {
  RecordTypeAnnotation(positionalFields: [_, ...]) => type,
  NamedType(
    element: ClassElement(
      name: 'Iterable' || 'List' || 'Set' || 'Stream' || 'Future',
      library: LibraryElement(isDartCore: true) ||
          LibraryElement(isDartAsync: true),
    ),
    typeArguments: TypeArgumentList(arguments: [final elementType]),
  ) =>
    _positionalRecord(elementType),
  _ => null,
};

/// Whether [method] overrides a member of a supertype.
bool _overrides(MethodDeclaration method) =>
    switch (method.declaredFragment?.element) {
      ExecutableElement(
        enclosingElement: final InterfaceElement container,
        :final name?,
        :final library,
      ) =>
        container.getOverridden(.forLibrary(library, name)) != null,
      _ => false,
    };
