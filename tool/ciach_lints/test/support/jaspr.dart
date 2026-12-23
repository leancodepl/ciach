/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// A stand-in for `package:jaspr`, with the parts of its styles API that the
/// Jaspr lints read.
library;

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

const jasprImport = "import 'package:jaspr/jaspr.dart';\n\n";

extension JasprPackage on AnalysisRuleTest {
  /// Adds the stand-in `package:jaspr` to the packages of the test.
  void addJasprPackage() {
    newPackage('jaspr').addFile('lib/jaspr.dart', r'''
class Unit {
  static const Unit zero = Unit.expression('0');

  const Unit.expression(this.value);

  final String value;
}

extension UnitExt on num {
  Unit get rem => Unit.expression('${this}rem');
  Unit get px => Unit.expression('${this}px');
}

typedef Padding = Spacing;
typedef Margin = Spacing;

class Spacing {
  const Spacing.fromLTRB(Unit left, Unit top, Unit right, Unit bottom);
  const Spacing.only({Unit? left, Unit? top, Unit? right, Unit? bottom});
  const Spacing.all(Unit value);
  const Spacing.symmetric({Unit? vertical, Unit? horizontal});
}

enum Display {
  flex('flex'),
  none('none');

  const Display(this.value);

  final String value;
}

class Flex {
  static const Flex none = Flex._('none');

  const Flex._(this.value);
  const Flex.grow(double grow) : value = '';

  final String value;
}

class Transition {
  static const Transition inherit = Transition._('inherit');

  const Transition._(this.value);

  final String value;
}

class Styles {
  const Styles({
    Display? display,
    Padding? padding,
    Unit? width,
    Flex? flex,
    double? opacity,
    Transition? transition,
    Map<String, String>? raw,
  });

  Styles styles({Display? display, Map<String, String>? raw}) => this;
}
''');
    writeTestPackageConfig2();
  }
}
