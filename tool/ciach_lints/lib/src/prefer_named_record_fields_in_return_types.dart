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

/// Flags each record type with positional fields in the return type of a
/// function, method or getter: `(int, int) f()`, `List<(int, int)> f()` and
/// `({(int, int) pair}) f()`. The parameter types of a function type aren't
/// flagged, because the caller passes those values in. A method that
/// overrides another one isn't flagged, because it keeps the return type of
/// the method that it overrides.
class PreferNamedRecordFieldsInReturnTypes() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_named_record_fields_in_return_types',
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

  void _check(TypeAnnotation? returnType) =>
      returnType?.accept(_PositionalRecords(rule));
}

/// Reports each record type with positional fields that it visits, except in
/// the parameter types of a function type.
class _PositionalRecords(final AnalysisRule rule)
    extends RecursiveAstVisitor<void> {
  @override
  void visitRecordTypeAnnotation(RecordTypeAnnotation node) {
    if (node.positionalFields.isNotEmpty) {
      rule.reportAtNode(node);
    }
    super.visitRecordTypeAnnotation(node);
  }

  @override
  void visitGenericFunctionType(GenericFunctionType node) =>
      node.returnType?.accept(this);
}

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
