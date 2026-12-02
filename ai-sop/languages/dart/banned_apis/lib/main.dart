// The APIs the architecture decisions ban, as an analyzer plugin: `dart analyze` and `flutter analyze` (and the IDE)
// report each use as an error naming the decision.
//
// Each entry of `banned` is '<library>::<name>' -> '<ADR and why>'. <name> is a top-level function, variable or class
// ('exit', 'HttpClient': a class bans every use of the type and its constructors) or a member of a class
// ('DateTime.now', 'Platform.environment', a constructor, a static or instance method, a getter). <library> is 'dart:io'
// style for the SDK (any SDK library matches, since dart:io re-exports dart:_http and others), or 'package:<name>' for
// a package (any library of that package matches). Uses are found by the resolved element, so an import prefix
// (`import 'dart:io' as io;`) or a tear-off does not hide them.
//
// One use that must stay is excepted on its own line: `// ignore: banned_apis/banned_api // <why>`. An ignore of this
// rule that suppresses nothing any more is itself an error (stale_banned_api_ignore), so the exceptions only shrink;
// `ignore_for_file` for this rule is an error too. (The analyzer's unnecessary_ignore does not see a plugin's ignores.)
//
// Copy this folder to tools/banned_apis and enable it in the root analysis_options.yaml:
//   plugins:
//     banned_apis:
//       path: tools/banned_apis
// Run `dart analyze` (a pure Dart repository) or `flutter analyze`; prove each entry bites by planting one use.
import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

/// The banned APIs, each with the decision that bans it.
const banned = <String, String>{
  'dart:core::DateTime.now': 'ADR-0007 time comes from the Clock port',
  'dart:io::HttpClient': 'ADR-0008 HTTP goes through the ApiClient',
};

final plugin = BannedApisPlugin();

class BannedApisPlugin extends Plugin {
  @override
  String get name => 'banned_apis';

  @override
  void register(PluginRegistry registry) {
    registry.registerWarningRule(BannedApi());
  }
}

class BannedApi extends MultiAnalysisRule {
  static const LintCode use = LintCode(
    'banned_api',
    "'{0}' is banned: {1}.",
    correctionMessage: 'Use what the decision names instead.',
    severity: DiagnosticSeverity.ERROR,
  );
  static const LintCode staleIgnore = LintCode(
    'stale_banned_api_ignore',
    'This ignore of banned_apis/banned_api suppresses nothing any more.',
    correctionMessage: 'Remove it, so the exceptions only shrink.',
    severity: DiagnosticSeverity.ERROR,
  );
  static const LintCode fileIgnore = LintCode(
    'banned_api_ignored_for_file',
    'banned_apis/banned_api cannot be ignored for a whole file.',
    correctionMessage: "Except each use on its line: '// ignore: banned_apis/banned_api // <why>'.",
    severity: DiagnosticSeverity.ERROR,
  );

  BannedApi() : super(name: 'banned_api', description: 'An API that an architecture decision bans.');

  @override
  List<DiagnosticCode> get diagnosticCodes => const [use, staleIgnore, fileIgnore];

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addCompilationUnit(this, _UnitVisitor(this, context));
  }
}

class _UnitVisitor extends SimpleAstVisitor<void> {
  _UnitVisitor(this.rule, this.context);
  final BannedApi rule;
  final RuleContext context;

  static final _ignore = RegExp(r'^//\s*ignore:(.*)$');
  static final _ignoreForFile = RegExp(r'^//\s*ignore_for_file:.*banned_apis/banned_api');
  final uses = <int>{};

  @override
  void visitCompilationUnit(CompilationUnit node) {
    uses.clear();
    node.accept(_UseFinder((use, member, why) {
      uses.add(node.lineInfo.getLocation(use.offset).lineNumber);
      rule.reportAtNode(use, diagnosticCode: BannedApi.use, arguments: [member, why]);
    }));
    final content = context.currentUnit?.content ?? '';
    for (Token? token = node.beginToken; token != null; token = token.next) {
      for (Token? comment = token.precedingComments; comment != null; comment = comment.next) {
        _checkComment(node, content, comment);
      }
      if (token.isEof) break;
    }
  }

  void _checkComment(CompilationUnit node, String content, Token comment) {
    final text = comment.lexeme;
    if (_ignoreForFile.hasMatch(text)) {
      rule.reportAtToken(comment, diagnosticCode: BannedApi.fileIgnore);
      return;
    }
    final m = _ignore.firstMatch(text);
    if (m == null || !m.group(1)!.split('//').first.contains('banned_apis/banned_api')) return;
    final line = node.lineInfo.getLocation(comment.offset).lineNumber;
    final lineStart = node.lineInfo.getOffsetOfLine(line - 1);
    final ownLine = content.substring(lineStart, comment.offset).trim().isEmpty;
    if (!uses.contains(ownLine ? line + 1 : line)) {
      rule.reportAtToken(comment, diagnosticCode: BannedApi.staleIgnore);
    }
  }
}

class _UseFinder extends RecursiveAstVisitor<void> {
  _UseFinder(this.report);
  final void Function(AstNode node, String member, String why) report;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _check(node, node.element);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedType(NamedType node) {
    _check(node, node.element);
    super.visitNamedType(node);
  }

  void _check(AstNode node, Element? element) {
    if (element == null) return;
    final library = element.library?.uri.toString();
    if (library == null) return;
    final owner = element.enclosingElement;
    final names = <String?>{
      element.name,
      if (owner is InterfaceElement) '${owner.name}.${element.name}',
      if (owner is InterfaceElement) owner.name,
    };
    for (final entry in banned.entries) {
      final at = entry.key.indexOf('::');
      final key = entry.key.substring(0, at);
      final member = entry.key.substring(at + 2);
      if (!names.contains(member) || !_sameLibrary(key, library)) continue;
      if (member == element.name && owner is InterfaceElement && !member.contains('.') && element is! InterfaceElement) {
        continue; // 'exit' bans the top-level function, not a method of the same name
      }
      report(node, member, entry.value);
      return;
    }
  }

  static bool _sameLibrary(String key, String library) {
    if (key.startsWith('dart:')) return library.startsWith('dart:');
    String package(String uri) => uri.startsWith('package:') ? uri.substring(8).split('/').first : uri;
    return key.startsWith('package:') && package(key) == package(library);
  }
}
