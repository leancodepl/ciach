/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:ciach_lints/src/avoid_empty_string_fallback.dart';
import 'package:ciach_lints/src/avoid_from_ltrb.dart';
import 'package:ciach_lints/src/avoid_immediately_invoked_async_closures.dart';
import 'package:ciach_lints/src/avoid_negated_iterable_predicates.dart';
import 'package:ciach_lints/src/avoid_parenthesized_plural.dart';
import 'package:ciach_lints/src/avoid_partly_named_function_type_parameters.dart';
import 'package:ciach_lints/src/avoid_raw_css_with_typed_parameter.dart';
import 'package:ciach_lints/src/avoid_redundant_null_check_patterns.dart';
import 'package:ciach_lints/src/avoid_redundant_pattern_field_names.dart';
import 'package:ciach_lints/src/avoid_search_loops.dart';
import 'package:ciach_lints/src/avoid_swallowing_catch_all.dart';
import 'package:ciach_lints/src/merge_identical_switch_arms.dart';
import 'package:ciach_lints/src/prefer_declaration_in_try.dart';
import 'package:ciach_lints/src/prefer_for_in_loop.dart';
import 'package:ciach_lints/src/prefer_if_null_map_assignment.dart';
import 'package:ciach_lints/src/prefer_iterable_where.dart';
import 'package:ciach_lints/src/prefer_let.dart';
import 'package:ciach_lints/src/prefer_min_max.dart';
import 'package:ciach_lints/src/prefer_multiline_string.dart';
import 'package:ciach_lints/src/prefer_named_record_fields_in_return_types.dart';
import 'package:ciach_lints/src/prefer_named_regex_groups.dart';
import 'package:ciach_lints/src/prefer_pattern_over_guard.dart';
import 'package:ciach_lints/src/prefer_selectors_before_let.dart';
import 'package:ciach_lints/src/prefer_single_string_literal.dart';
import 'package:ciach_lints/src/prefer_spread_copy.dart';
import 'package:ciach_lints/src/prefer_variable_pattern_first.dart';
import 'package:ciach_lints/src/unnecessary_type_argument.dart';
import 'package:ciach_lints/src/version_matches_pubspec.dart';

final plugin = CiachLintsPlugin();

final class CiachLintsPlugin() extends Plugin {
  @override
  String get name => 'ciach_lints';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(PreferLet())
      ..registerFixForRule(PreferLet.code, ReplaceWithLet.new)
      ..registerWarningRule(VersionMatchesPubspec())
      ..registerFixForRule(
        VersionMatchesPubspec.code,
        UpdateConstantVersion.new,
      )
      ..registerFixForRule(VersionMatchesPubspec.code, UpdatePubspecVersion.new)
      ..registerWarningRule(PreferMultilineString())
      ..registerFixForRule(
        PreferMultilineString.code,
        ConvertToMultilineString.new,
      )
      ..registerWarningRule(PreferSingleStringLiteral())
      ..registerFixForRule(
        PreferSingleStringLiteral.code,
        JoinAdjacentStrings.new,
      )
      ..registerWarningRule(AvoidEmptyCollectionFallback())
      ..registerFixForRule(
        AvoidEmptyCollectionFallback.code,
        SkipNullCollection.new,
      )
      ..registerWarningRule(PreferPatternOverGuard())
      ..registerFixForRule(
        PreferPatternOverGuard.code,
        MoveGuardIntoPattern.new,
      )
      ..registerWarningRule(AvoidNegatedIterablePredicates())
      ..registerFixForRule(
        AvoidNegatedIterablePredicates.code,
        RemoveNegation.new,
      )
      ..registerWarningRule(MergeIdenticalSwitchArms())
      ..registerFixForRule(MergeIdenticalSwitchArms.code, MergeSwitchArms.new)
      ..registerWarningRule(PreferForInLoop())
      ..registerFixForRule(PreferForInLoop.code, LoopOverElements.new)
      ..registerWarningRule(PreferNamedRecordFieldsInReturnTypes())
      ..registerWarningRule(PreferNamedRegexGroups())
      ..registerWarningRule(AvoidImmediatelyInvokedAsyncClosures())
      ..registerWarningRule(AvoidSwallowingCatchAll())
      ..registerWarningRule(PreferDeclarationInTry())
      ..registerFixForRule(
        PreferDeclarationInTry.code,
        MoveDeclarationIntoTry.new,
      )
      ..registerWarningRule(AvoidEmptyStringFallback())
      ..registerFixForRule(
        AvoidEmptyStringFallback.code,
        MoveFallbackToChainEnd.new,
      )
      ..registerFixForRule(
        AvoidEmptyCollectionFallback.code,
        MoveFallbackToChainEnd.new,
      )
      ..registerWarningRule(PreferSelectorsBeforeLet())
      ..registerFixForRule(
        PreferSelectorsBeforeLet.code,
        MoveSelectorsBeforeLet.new,
      )
      ..registerWarningRule(UnnecessaryTypeArgument())
      ..registerFixForRule(UnnecessaryTypeArgument.code, RemoveTypeArgument.new)
      ..registerWarningRule(PreferIterableWhere())
      ..registerFixForRule(PreferIterableWhere.code, ReplaceWithWhere.new)
      ..registerWarningRule(PreferMinMax())
      ..registerFixForRule(PreferMinMax.code, ReplaceWithMinMax.new)
      ..registerWarningRule(AvoidSearchLoops())
      ..registerFixForRule(AvoidSearchLoops.code, ReplaceSearchLoop.new)
      ..registerWarningRule(PreferIfNullMapAssignment())
      ..registerFixForRule(
        PreferIfNullMapAssignment.code,
        ReplaceWithIfNullAssignment.new,
      )
      ..registerWarningRule(AvoidRedundantPatternFieldNames())
      ..registerFixForRule(
        AvoidRedundantPatternFieldNames.code,
        RemovePatternFieldName.new,
      )
      ..registerWarningRule(PreferVariablePatternFirst())
      ..registerFixForRule(
        PreferVariablePatternFirst.code,
        MoveVariablePatternFirst.new,
      )
      ..registerWarningRule(AvoidRedundantNullCheckPatterns())
      ..registerFixForRule(
        AvoidRedundantNullCheckPatterns.code,
        RemoveNullCheckPattern.new,
      )
      ..registerWarningRule(AvoidPartlyNamedFunctionTypeParameters())
      ..registerWarningRule(AvoidParenthesizedPlural())
      ..registerWarningRule(AvoidFromLtrb())
      ..registerFixForRule(AvoidFromLtrb.code, NameSides.new)
      ..registerWarningRule(AvoidRawCssWithTypedParameter())
      ..registerWarningRule(PreferSpreadCopy())
      ..registerFixForRule(PreferSpreadCopy.code, ReplaceWithSpread.new);
  }
}
