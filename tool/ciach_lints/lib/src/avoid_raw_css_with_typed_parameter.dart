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
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:ciach_lints/src/jaspr.dart';
import 'package:collection/collection.dart';

/// Flags a key of the `raw` map of a `Styles` call from `package:jaspr`, such
/// as `'display'` in `Styles(raw: {'display': 'flex'})`, when a typed
/// parameter of the same call can write the property and its value.
///
/// A value with `!important` is never flagged, because no typed parameter
/// writes one.
class AvoidRawCssWithTypedParameter() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_raw_css_with_typed_parameter',
    "The 'Styles' parameter '{1}' can set the '{0}' property.",
    correctionMessage: "Try setting it with '{1}' instead of 'raw'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addNamedArgument(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitNamedArgument(NamedArgument node) {
    if ((node.correspondingParameter?.enclosingElement, node.argumentExpression)
        case (
          final ExecutableElement executable,
          SetOrMapLiteral(:final elements),
        )
        when node.name.lexeme == 'raw' && isDeclaredInJaspr(executable)) {
      for (final entry in elements.whereType<MapLiteralEntry>()) {
        if (_typedParameterFor(executable, entry) case final parameter?) {
          rule.reportAtNode(
            entry.key,
            arguments: [parameter.css, parameter.name],
          );
        }
      }
    }
  }
}

/// Returns the typed parameter of [executable] that can write [entry] of its
/// `raw` map, or `null` when no parameter can.
_TypedParameter? _typedParameterFor(
  ExecutableElement executable,
  MapLiteralEntry entry,
) {
  final typed = switch (entry.key) {
    SimpleStringLiteral(:final value) => _typedParameters[value],
    _ => null,
  };
  final value = switch (entry.value) {
    StringLiteral(:final stringValue?) => stringValue.trim(),
    _ => null,
  };
  if (typed == null || (value?.contains('!important') ?? false)) {
    return null;
  }
  final parameter = executable.formalParameters.firstWhereOrNull(
    (parameter) => parameter.isNamed && parameter.name == typed.name,
  );
  return parameter != null && typed.values.accepts(value, parameter.type)
      ? typed
      : null;
}

/// A CSS property that a typed parameter of `Styles` writes.
class const _TypedParameter(
  /// The CSS property, such as `padding-top`.
  final String css,

  /// The parameter, such as `padding`.
  final String name,
  final _Values values,
);

/// The values of a CSS property that its typed parameter can write.
enum _Values() {
  /// Every value: the parameter's type is built from `Unit` or `Color`,
  /// which take any CSS expression.
  any,

  /// A keyword that a constant of the parameter's type holds in its `value`
  /// field, such as `flex` for `Display.flex`.
  keywords,

  /// A number.
  numbers,

  /// A keyword or a number.
  keywordsAndNumbers;

  /// Returns whether the parameter of [type] can write [value], the raw
  /// value when it is a string literal.
  bool accepts(String? value, DartType type) => switch (this) {
    any => true,
    keywords => value != null && _keywordsOf(type).contains(value),
    numbers => value != null && num.tryParse(value) != null,
    keywordsAndNumbers =>
      keywords.accepts(value, type) || numbers.accepts(value, type),
  };
}

/// Returns the `value` fields of the static constants of [type], such as
/// `flex` for `Display.flex`.
Set<String> _keywordsOf(DartType type) => switch (type) {
  InterfaceType(:final element) => {
    for (final field in element.fields)
      if (field.isStatic && field.isConst)
        ?field.computeConstantValue()?.getField('value')?.toStringValue(),
  },
  _ => const {},
};

/// The CSS properties that the typed parameters of `Styles` write, read from
/// Jaspr 0.23.5: `lib/src/dom/styles/styles.dart` and the `styles` getters
/// of the types in `lib/src/dom/styles/properties/`.
///
/// It leaves out the properties that a parameter can't write alone:
/// - `content`, which the parameter always quotes.
/// - `top`, `left`, `bottom` and `right`, which `position` writes only with
///   a `position` keyword.
/// - `-webkit-user-select`, which `userSelect` writes only with
///   `user-select`.
/// - The properties whose keywords are constants of a type that the
///   parameter's type takes, such as `border-style` and `overflow-x`.
/// - The grid properties that take lists of tracks or lines.
final Map<String, _TypedParameter> _typedParameters = {
  for (final (name, values, properties)
      in const <(String, _Values, List<String>)>[
        ('width', .any, ['width']),
        ('height', .any, ['height']),
        ('minWidth', .any, ['min-width']),
        ('minHeight', .any, ['min-height']),
        ('maxWidth', .any, ['max-width']),
        ('maxHeight', .any, ['max-height']),
        (
          'padding',
          .any,
          [
            'padding',
            'padding-top',
            'padding-right',
            'padding-bottom',
            'padding-left',
          ],
        ),
        (
          'margin',
          .any,
          [
            'margin',
            'margin-top',
            'margin-right',
            'margin-bottom',
            'margin-left',
          ],
        ),
        (
          'border',
          .any,
          [
            'border-color',
            'border-width',
            'border-top-color',
            'border-right-color',
            'border-bottom-color',
            'border-left-color',
            'border-top-width',
            'border-right-width',
            'border-bottom-width',
            'border-left-width',
          ],
        ),
        ('border', .keywords, ['border']),
        (
          'radius',
          .any,
          [
            'border-radius',
            'border-top-left-radius',
            'border-top-right-radius',
            'border-bottom-right-radius',
            'border-bottom-left-radius',
          ],
        ),
        ('outline', .any, ['outline-color', 'outline-width', 'outline-offset']),
        ('outline', .keywords, ['outline']),
        ('gap', .any, ['gap', 'row-gap', 'column-gap']),
        ('flex', .any, ['flex-basis']),
        ('flex', .numbers, ['flex-grow', 'flex-shrink']),
        ('flex', .keywordsAndNumbers, ['flex']),
        ('color', .any, ['color']),
        ('backgroundColor', .any, ['background-color']),
        ('fontSize', .any, ['font-size']),
        ('textIndent', .any, ['text-indent']),
        ('letterSpacing', .any, ['letter-spacing']),
        ('wordSpacing', .any, ['word-spacing']),
        ('lineHeight', .any, ['line-height']),
        ('opacity', .numbers, ['opacity']),
        ('order', .numbers, ['order']),
        ('zIndex', .keywordsAndNumbers, ['z-index']),
        ('all', .keywords, ['all']),
        ('display', .keywords, ['display']),
        ('position', .keywords, ['position']),
        ('aspectRatio', .keywords, ['aspect-ratio']),
        ('boxSizing', .keywords, ['box-sizing']),
        ('visibility', .keywords, ['visibility']),
        ('overflow', .keywords, ['overflow']),
        ('appearance', .keywords, ['appearance']),
        ('shadow', .keywords, ['box-shadow']),
        ('filter', .keywords, ['filter']),
        ('backdropFilter', .keywords, ['backdrop-filter']),
        ('cursor', .keywords, ['cursor']),
        ('userSelect', .keywords, ['user-select']),
        ('pointerEvents', .keywords, ['pointer-events']),
        ('animation', .keywords, ['animation']),
        ('transition', .keywords, ['transition']),
        ('transform', .keywords, ['transform']),
        ('flexDirection', .keywords, ['flex-direction']),
        ('flexWrap', .keywords, ['flex-wrap']),
        ('justifyContent', .keywords, ['justify-content']),
        ('alignItems', .keywords, ['align-items']),
        ('alignContent', .keywords, ['align-content']),
        ('justifyItems', .keywords, ['justify-items']),
        ('alignSelf', .keywords, ['align-self']),
        ('justifySelf', .keywords, ['justify-self']),
        ('gridPlacement', .keywords, ['grid-area']),
        ('listStyle', .keywords, ['list-style-type']),
        ('listImage', .keywords, ['list-style-image']),
        ('listPosition', .keywords, ['list-style-position']),
        ('textAlign', .keywords, ['text-align']),
        ('fontFamily', .keywords, ['font-family']),
        ('fontWeight', .keywords, ['font-weight']),
        ('fontStyle', .keywords, ['font-style']),
        ('textDecoration', .keywords, ['text-decoration']),
        ('textTransform', .keywords, ['text-transform']),
        ('textShadow', .keywords, ['text-shadow']),
        ('textOverflow', .keywords, ['text-overflow']),
        ('whiteSpace', .keywords, ['white-space']),
        ('quotes', .keywords, ['quotes']),
        ('backgroundImage', .keywords, ['background-image']),
        ('backgroundOrigin', .keywords, ['background-origin']),
        ('backgroundPosition', .keywords, ['background-position']),
        ('backgroundAttachment', .keywords, ['background-attachment']),
        ('backgroundRepeat', .keywords, ['background-repeat']),
        ('backgroundSize', .keywords, ['background-size']),
        ('backgroundClip', .keywords, ['background-clip']),
      ])
    for (final css in properties) css: .new(css, name, values),
};
