import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'vocab.dart';

class InstrumentNeutralVocabulary extends AnalysisRule {
  static const LintCode code = LintCode(
    'instrument_neutral_vocabulary',
    "'{0}' is instrument specific and not allowed in this package.",
    correctionMessage: 'Use role, instrument or visualizer, and keep the specifics in instrument_kit or the app.',
    severity: DiagnosticSeverity.WARNING,
  );

  InstrumentNeutralVocabulary()
    : super(
        name: 'instrument_neutral_vocabulary',
        description:
            'Forbids piano, hand and keyboard anywhere in score_model, score_io and practice_engine, '
            'comments and strings included.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addCompilationUnit(this, _Visitor(this, context));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final InstrumentNeutralVocabulary rule;
  final RuleContext context;

  @override
  void visitCompilationUnit(CompilationUnit node) {
    final unit = context.currentUnit;
    if (unit == null || !isGuarded(unit.file.path)) return;
    for (final (offset, length, word) in findForbidden(unit.content)) {
      rule.reportAtOffset(offset, length, arguments: [word]);
    }
  }
}
