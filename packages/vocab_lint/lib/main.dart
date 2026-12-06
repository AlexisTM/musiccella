import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/rule.dart';

final plugin = VocabLintPlugin();

class VocabLintPlugin extends Plugin {
  @override
  String get name => 'vocab_lint';

  @override
  void register(PluginRegistry registry) {
    registry.registerWarningRule(InstrumentNeutralVocabulary());
  }
}
