// Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in [adrFolder]
// and its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
// heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an
// ADR whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an
// adopted ADR kept in its own format, under "## <its file name>" in the register [register] in the ADR folder, of the
// form "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a path does not exist (`path:line` and
// `path#Name` are read as `path`), or a review-only line gives no reason. README.md, template* and the register are not
// ADRs; proposed and superseded decisions are not checked.
//
// Copy this file next to the architecture test (test/architecture/) and set [adrFolder]. In a Flutter package replace
// the import of package:test/test.dart with package:flutter_test/flutter_test.dart. The root is ADR_REPOSITORY_ROOT when
// set, else the nearest folder above the current folder holding .git.
import 'dart:io';

import 'package:test/test.dart';

/// The ADR folder, from the repository root.
const adrFolder = 'docs/adr';

/// The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
const register = 'enforced-by.md';

const _kinds = ['compile', 'analyzer', 'architecture-test', 'behaviour-test', 'review-only'];
final _line = RegExp(r'^- `([a-z-]+)`:\s*(.*)$');
final _firstPath = RegExp(r'^`([^`]+)`');

void main() {
  test('every accepted decision names an enforcement that exists', () {
    final root = _repositoryRoot();
    final folder = Directory('$root/$adrFolder');
    if (!folder.existsSync()) fail('no ADR folder at $adrFolder: set adrFolder at the top of this test');

    final problems = <String>[];
    final registerFile = File('${folder.path}/$register');
    final registerText = registerFile.existsSync() ? registerFile.readAsStringSync() : '';
    final adrs = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.md')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final adr in adrs) {
      final name = adr.uri.pathSegments.last;
      if (name == register || name.toLowerCase() == 'readme.md' || name.toLowerCase().startsWith('template')) continue;
      final text = adr.readAsStringSync().replaceAll('\r\n', '\n');
      final status = _statusOf(text);
      if (status == null) {
        problems.add("$name: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)");
        continue;
      }
      if (!status.startsWith('accepted')) continue;

      var lines = _section(text, 'Enforced by');
      if (lines.isEmpty) lines = _section(registerText, name);
      if (lines.isEmpty) {
        problems.add("$name: accepted, but no line under '## Enforced by'");
        continue;
      }
      for (final line in lines) {
        final m = _line.firstMatch(line);
        if (m == null) {
          problems.add("$name: '$line' is not '- `kind`: `path` ...'");
          continue;
        }
        final kind = m[1]!;
        final rest = m[2]!.trim();
        if (!_kinds.contains(kind)) {
          problems.add("$name: unknown kind '$kind' (one of ${_kinds.join(', ')})");
          continue;
        }
        if (kind == 'review-only') {
          if (rest.length < 20 || rest.toLowerCase().contains('not yet enforced')) {
            problems.add('$name: review-only needs the reason no check can decide it and what a reviewer looks for');
          }
          continue;
        }
        final path = _firstPath.firstMatch(rest);
        if (path == null) {
          problems.add("$name: '$kind' names no file or setting in backticks");
          continue;
        }
        final file = path[1]!.replaceFirst(RegExp(r'[:#].*$'), '');
        if (!File('$root/$file').existsSync() && !Directory('$root/$file').existsSync()) {
          problems.add("$name: '$kind' names $file, which does not exist");
        }
      }
    }
    if (problems.isNotEmpty) fail('Decisions without a working enforcement:\n${problems.join('\n')}');
  });
}

/// The "- " lines under the level-2 heading "## [heading]".
List<String> _section(String text, String heading) {
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  final start = lines.indexWhere((l) => l.trimRight() == '## $heading');
  if (start < 0) return [];
  final body = <String>[];
  for (final l in lines.skip(start + 1)) {
    if (l.startsWith('## ')) break;
    if (l.startsWith('- ')) body.add(l.trimRight());
  }
  return body;
}

/// The status in any common form, lower-cased, or null when none can be read.
String? _statusOf(String text) {
  final forms = [
    RegExp(r'^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}([A-Za-z]+)', multiLine: true, caseSensitive: false), // Status: X, **Status:** X, **Status**: X
    RegExp(r'^#{2,3}\s*Status\s*\n\s*\*{0,2}([A-Za-z]+)', multiLine: true, caseSensitive: false), // ## Status, the value below
    RegExp(r'^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}([A-Za-z]+)', multiLine: true, caseSensitive: false), // | **Status** | Accepted |
  ];
  for (final form in forms) {
    final m = form.firstMatch(text);
    if (m != null) return m[1]!.toLowerCase();
  }
  final frontMatter = RegExp(r'^---[ \t]*\n([\s\S]*?)\n---[ \t]*$', multiLine: true).firstMatch(text);
  if (frontMatter != null && frontMatter.start == 0) {
    final m = RegExp(r'^status:\s*"?([A-Za-z]+)', multiLine: true, caseSensitive: false).firstMatch(frontMatter[1]!);
    if (m != null) return m[1]!.toLowerCase();
  }
  return null;
}

String _repositoryRoot() {
  final fromEnvironment = Platform.environment['ADR_REPOSITORY_ROOT'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) return fromEnvironment;
  for (var dir = Directory.current.absolute; ; dir = dir.parent) {
    if (Directory('${dir.path}/.git').existsSync() || File('${dir.path}/.git').existsSync()) return dir.path;
    if (dir.parent.path == dir.path) throw StateError('no repository root above ${Directory.current.path}; set ADR_REPOSITORY_ROOT');
  }
}
