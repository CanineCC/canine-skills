// The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
// one scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
// scenarios while its spec still has open questions.
//
// A spec is <specFolder>/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
// open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a test() or
// testWidgets() call in a feature folder under [scenarioFolder], whose description starts with its example id:
//
//   test('ORD-1: a paid, unshipped order that is cancelled is refunded in full', () { ... });
//
// The feature folder order_cancellation (or order-cancellation, or OrderCancellation) belongs to order-cancellation.md.
// The layout is checked here too: a test in [scenarioFolder] whose description does not start with exactly one
// '<ID>: ', or one outside a feature folder, fails. Only this file is exempt. The files are read, not run, so a scenario
// that does not compile is still counted; the description must be a string literal.
//
// Copy this file into [scenarioFolder] of the package that holds the scenarios (test/specs/) and set [specFolder]. In a
// Flutter package replace the import of package:test/test.dart with package:flutter_test/flutter_test.dart. The root for
// the specs is SPEC_REPOSITORY_ROOT when set, else the nearest folder above the current folder holding .git; the
// scenario folder is read from the package the tests run in (dart test and flutter test run in the package's folder).
import 'dart:io';

import 'package:test/test.dart';

/// The spec folder, from the repository root.
const specFolder = 'docs/specs';

/// The scenario folder, from the root of the package the tests run in; one folder per feature under it.
const scenarioFolder = 'test/specs';

/// The calls that declare a scenario.
const scenarioCalls = {'test', 'testWidgets'};

/// This file, which holds no scenario.
const _thisFile = 'specs_match_their_examples_test.dart';

final _specExampleId = RegExp(r'^### Example ([A-Z][A-Z0-9]*-\d+):', multiLine: true);
final _specOpenQuestion = RegExp(r'^- \[ \] (.+)$', multiLine: true);
final _specStatus = RegExp(r'^Status:\s*(\w+)', multiLine: true);
final _scenarioId = RegExp(r'^([A-Z][A-Z0-9]*-\d+): \S');

void main() {
  test('specs match their examples', () {
    final specs = _readSpecs();
    final problems = <String>[];
    final scenarios = _readScenarios(problems);

    final byId = <String, List<_Scenario>>{};
    for (final s in scenarios) {
      byId.putIfAbsent(s.id, () => []).add(s);
    }
    for (final id in byId.keys.toList()..sort()) {
      final group = byId[id]!;
      if (group.length > 1) {
        problems.add('$id is proved by ${group.length} scenarios (${group.map((s) => s.name).join(', ')}): one example, one scenario');
      }
      for (final s in group) {
        final home = specs.where((spec) => spec.examples.contains(id)).firstOrNull;
        if (home == null) {
          problems.add('${s.name} proves $id, which no spec in $specFolder holds');
        } else if (home.name != s.feature) {
          problems.add('${s.name} proves $id from ${home.name}.md, but sits in the feature folder for ${s.feature}.md');
        }
      }
    }

    for (final spec in specs) {
      final built = scenarios.where((s) => s.feature == spec.name).length;
      if (spec.openQuestions.isNotEmpty && (spec.status == 'Agreed' || built > 0)) {
        problems.add('${spec.name}.md has open questions (${spec.openQuestions.join('; ')}): answer them before it is agreed or built');
      }
      if (spec.status != 'Agreed') continue;
      for (final id in spec.examples.where((id) => !byId.containsKey(id))) {
        problems.add('$id in ${spec.name}.md has no scenario');
      }
    }

    if (problems.isNotEmpty) fail('Specs and scenarios disagree:\n${problems.join('\n')}');
  });
}

class _Spec {
  _Spec(this.name, this.status, this.examples, this.openQuestions);
  final String name, status;
  final List<String> examples, openQuestions;
}

class _Scenario {
  _Scenario(this.id, this.name, this.feature);
  final String id, name, feature;
}

List<_Spec> _readSpecs() {
  final folder = Directory('${_specRepositoryRoot()}/$specFolder');
  if (!folder.existsSync()) return [];
  final files = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.md')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return [
    for (final f in files)
      () {
        final text = f.readAsStringSync().replaceAll('\r\n', '\n');
        final at = text.indexOf('## Open questions');
        final name = f.uri.pathSegments.last;
        return _Spec(
          name.substring(0, name.length - 3),
          _specStatus.firstMatch(text)?[1] ?? 'Agreed',
          [for (final m in _specExampleId.allMatches(text)) m[1]!],
          at < 0 ? [] : [for (final m in _specOpenQuestion.allMatches(text.substring(at))) m[1]!.trim()],
        );
      }(),
  ];
}

/// Every scenario call in the test files under [scenarioFolder], with its example id, and the layout breaches.
List<_Scenario> _readScenarios(List<String> problems) {
  final folder = Directory(scenarioFolder);
  if (!folder.existsSync()) {
    problems.add('no scenario folder $scenarioFolder in ${Directory.current.path}: set scenarioFolder at the top of this test');
    return [];
  }
  final files = folder.listSync(recursive: true, followLinks: false).whereType<File>()
      .where((f) => f.path.endsWith('_test.dart')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final scenarios = <_Scenario>[];
  for (final file in files) {
    final rel = file.path.substring(folder.path.length + 1);
    final slash = rel.indexOf('/');
    final featureFolder = slash < 0 ? '' : rel.substring(0, slash);
    if (featureFolder.isEmpty && rel == _thisFile) continue;
    final List<_Call> calls;
    try {
      calls = _scenarioCallsIn(file.readAsStringSync());
    } on FormatException catch (e) {
      problems.add('$rel cannot be read as Dart: ${e.message}');
      continue;
    }
    for (final call in calls) {
      final name = '$rel:${call.line}';
      if (featureFolder.isEmpty) {
        problems.add('$name is a scenario outside a feature folder: move it into the folder of its spec');
        continue;
      }
      final description = call.description;
      final id = description == null ? null : _scenarioId.firstMatch(description)?[1];
      if (id == null) {
        final shown = description == null ? 'a description that is not a string literal' : "'$description'";
        problems.add("$name has $shown, which does not start with its example id: write '<ID>: <what happens>' (an id like ORD-1)");
        continue;
      }
      scenarios.add(_Scenario(id, name, _kebab(featureFolder)));
    }
  }
  return scenarios;
}

class _Call {
  _Call(this.description, this.line);
  final String? description;
  final int line;
}

/// The calls of [scenarioCalls] in [source], each with its first argument when that is a string literal.
List<_Call> _scenarioCallsIn(String source) {
  final tokens = _tokens(source);
  final calls = <_Call>[];
  for (var i = 0; i + 1 < tokens.length; i++) {
    final t = tokens[i];
    if (t.kind != _Kind.word || !scenarioCalls.contains(t.text) || tokens[i + 1].text != '(') continue;
    if (i > 0 && (tokens[i - 1].text == '.' || tokens[i - 1].kind == _Kind.word)) continue; // a method, or a declaration
    final next = i + 2 < tokens.length ? tokens[i + 2] : null;
    calls.add(_Call(next?.kind == _Kind.string ? next!.text : null, t.line));
  }
  return calls;
}

enum _Kind { word, string, other }

class _Token {
  _Token(this.kind, this.text, this.line);
  final _Kind kind;
  final String text;
  final int line;
}

/// A small Dart lexer: words, string literals (their text, interpolations kept as written) and single characters;
/// comments are skipped.
List<_Token> _tokens(String s) {
  final tokens = <_Token>[];
  var i = 0;
  var line = 1;
  final word = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

  void advance(int to) {
    line += '\n'.allMatches(s.substring(i, to)).length;
    i = to;
  }

  int skipComment(int at) {
    if (s.startsWith('//', at)) {
      final end = s.indexOf('\n', at);
      return end < 0 ? s.length : end;
    }
    var depth = 0;
    var j = at;
    do {
      if (j >= s.length) throw const FormatException('an unclosed comment');
      if (s.startsWith('/*', j)) {
        depth++;
        j += 2;
      } else if (s.startsWith('*/', j)) {
        depth--;
        j += 2;
      } else {
        j++;
      }
    } while (depth > 0);
    return j;
  }

  late int Function(int at) skipString;

  /// From just after '${' to just after its '}'.
  int skipInterpolation(int j) {
    var depth = 1;
    while (j < s.length) {
      final c = s[j];
      if (s.startsWith('//', j) || s.startsWith('/*', j)) {
        j = skipComment(j);
      } else if (c == "'" || c == '"' || ((c == 'r' || c == 'R') && j + 1 < s.length && (s[j + 1] == "'" || s[j + 1] == '"'))) {
        j = skipString(j);
      } else if (c == '{') {
        depth++;
        j++;
      } else if (c == '}') {
        if (--depth == 0) return j + 1;
        j++;
      } else {
        j++;
      }
    }
    throw const FormatException('an unclosed interpolation');
  }

  /// From the string's first character (r or a quote) to just after its closing quote.
  skipString = (int at) {
    var j = at;
    final raw = s[j] == 'r' || s[j] == 'R';
    if (raw) j++;
    final quote = s.startsWith("'''", j) ? "'''" : s.startsWith('"""', j) ? '"""' : s[j];
    j += quote.length;
    while (j < s.length) {
      if (s.startsWith(quote, j)) return j + quote.length;
      final c = s[j];
      if (!raw && c == r'\') {
        j += 2;
      } else if (!raw && s.startsWith(r'${', j)) {
        j = skipInterpolation(j + 2);
      } else if (quote.length == 1 && c == '\n') {
        throw const FormatException('a string not closed on its line');
      } else {
        j++;
      }
    }
    throw const FormatException('an unclosed string');
  };

  while (i < s.length) {
    final c = s[i];
    if (s.startsWith('//', i) || s.startsWith('/*', i)) {
      advance(skipComment(i));
    } else if (c.trim().isEmpty) {
      advance(i + 1);
    } else if (c == "'" || c == '"' || ((c == 'r' || c == 'R') && i + 1 < s.length && (s[i + 1] == "'" || s[i + 1] == '"'))) {
      final end = skipString(i);
      final raw = c == 'r' || c == 'R';
      final open = raw ? i + 1 : i;
      final quoteLength = s.startsWith("'''", open) || s.startsWith('"""', open) ? 3 : 1;
      tokens.add(_Token(_Kind.string, s.substring(open + quoteLength, end - quoteLength), line));
      advance(end);
    } else if (word.matchAsPrefix(s, i) case final m?) {
      tokens.add(_Token(_Kind.word, m[0]!, line));
      advance(m.end);
    } else {
      tokens.add(_Token(_Kind.other, c, line));
      advance(i + 1);
    }
  }
  return tokens;
}

/// A feature folder's name as its spec's name: OrderCancellation, order_cancellation and order-cancellation all become
/// order-cancellation; PayInAWeek becomes pay-in-a-week and ImportCSVFile import-csv-file.
String _kebab(String folder) => folder
    .replaceAll(RegExp(r'(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])'), '-')
    .replaceAll('_', '-')
    .toLowerCase();

String _specRepositoryRoot() {
  final fromEnvironment = Platform.environment['SPEC_REPOSITORY_ROOT'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) return fromEnvironment;
  for (var dir = Directory.current.absolute; ; dir = dir.parent) {
    if (Directory('${dir.path}/.git').existsSync() || File('${dir.path}/.git').existsSync()) return dir.path;
    if (dir.parent.path == dir.path) throw StateError('no repository root above ${Directory.current.path}; set SPEC_REPOSITORY_ROOT');
  }
}
