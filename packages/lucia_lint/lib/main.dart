/// `lucia_lint`: IDE diagnostics and quick fixes for Lucia (FR-76).
///
/// ```yaml
/// # analysis_options.yaml
/// plugins:
///   lucia_lint: ^0.11.2
///     # opt in to the strict rule:
///     # diagnostics:
///     #   lucia_change_outside_action: true
/// ```
library;

import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/assists.dart';
import 'src/build_rules.dart';
import 'src/fixes.dart';
import 'src/lean_rules.dart';
import 'src/rules.dart';
import 'src/storage_rules.dart';

export 'src/assists.dart';
export 'src/build_rules.dart';
export 'src/fixes.dart';
export 'src/lean_rules.dart';
export 'src/rules.dart';
export 'src/storage_rules.dart';

/// The plugin the analysis server loads.
final plugin = LuciaPlugin();

/// Registers Lucia's rules and quick fixes.
class LuciaPlugin extends Plugin {
  /// Creates the plugin; the analysis server uses [plugin].
  LuciaPlugin();

  @override
  String get name => 'lucia_lint';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(StateMutated())
      ..registerWarningRule(StoreRefNotTopLevel())
      ..registerWarningRule(ScopeReadOutsideFactory())
      ..registerWarningRule(StoreNotDisposed())
      ..registerWarningRule(ProtectedMember())
      ..registerWarningRule(DerivedReturnsView())
      ..registerWarningRule(CollectionSelfAlias())
      ..registerWarningRule(AsyncCellUnawaitedInTest())
      ..registerWarningRule(ScopeCreateInstance())
      ..registerWarningRule(DebounceWithoutDispose())
      ..registerWarningRule(ReadOutsideWatch())
      ..registerWarningRule(ChangeDuringBuild())
      ..registerWarningRule(CreatedInBuild())
      ..registerWarningRule(ContextBesideScope())
      ..registerWarningRule(StorageAfterRunApp())
      ..registerWarningRule(PreferWatchText())
      ..registerWarningRule(PreferLeanIntCell())
      ..registerLintRule(ChangeOutsideAction())
      ..registerFixForRule(StateMutated.code, ReplaceAddWithSet.new)
      ..registerFixForRule(ChangeOutsideAction.code, WrapInAction.new)
      ..registerFixForRule(DerivedReturnsView.code, ReturnCopy.new)
      ..registerFixForRule(ReadOutsideWatch.code, WrapInWatch.new)
      ..registerFixForRule(PreferWatchText.code, UseWatchText.new)
      ..registerFixForRule(PreferLeanIntCell.code, UseLeanIntCell.new)
      ..registerAssist(WrapWithWatch.new)
      ..registerAssist(ConvertToWatchWidget.new);
  }
}
