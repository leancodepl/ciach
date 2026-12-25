/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/never_read_fields.dart';

/// What a run reports, sorted by location.
typedef Settled = ({
  List<UnusedDeclaration> unused,
  List<UnusedDeclaration> docOnly,
  List<UnusedDeclaration> testOnly,
  List<NeverReadField> neverRead,
  List<RecoveredReference> recovered,
  List<EmptiedContainer> emptied,
});

/// What one round settles.
typedef RoundVerdicts = ({
  List<UnusedDeclaration> unused,
  List<UnusedDeclaration> docOnly,
  List<RecoveredReference> recovered,

  /// The used candidates, by index, that are not suppressed.
  List<int> used,
});
