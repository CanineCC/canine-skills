// The architecture decisions as a test: "files under path P (or in package P) must not use X". The decisions are lines
// in architecture-rules.txt at the repository root, each naming its ADR after '#':
//
//   forbid path:lib/domain/ -> package:shop/data/              # ADR-0002 the domain knows nothing of how it is stored
//   forbid path:lib/domain/ -> package:flutter                 # ADR-0003 the domain is plain Dart
//   forbid pkg:billing -> dart:io                              # ADR-0005 billing never touches files or processes
//
// path: matches files by their path from the repository root (packages/app/lib/domain/ in a workspace). pkg: matches
// the files of a package by the name in its pubspec.yaml (pkg:billing: everything in that package, test/ and bin/
// included), or the libraries under a folder of its lib/ (pkg:billing/src/ledger/). The right-hand side is an import URI:
// dart:io, package:dio (every library of that package), package:shop/data/ (every library under lib/data/ of shop), or
// one library (package:shop/data/db.dart). A use is an import or an export, deferred and conditional ones included
// (every URI of `import 'a.dart' if (dart.library.io) 'b.dart'`); a relative import inside lib/ is read as the package
// URI it names (`../data/db.dart` from package:shop/domain/order.dart is package:shop/data/db.dart). In Dart a library
// is used only through an import, so this sees every direct use. Generated files (a "GENERATED CODE - DO NOT MODIFY BY
// HAND" or "Generated file. Do not edit." header) are not checked.
//
// A breach is reported with its file and line:
//
//   ARCH001 lib/domain/order.dart:3 must not use package:shop/data/db.dart (ADR-0002 ...; rule 'forbid path:lib/domain/ -> package:shop/data/')
//
// Today's known breaches are lines in architecture-exceptions.txt, one per file and imported URI
// (lib/domain/legacy.dart -> package:shop/data/db.dart). An exception covers that URI in that file only: another URI
// imported by that file, or the same URI in another file, still fails. An exception that matches nothing any more is
// ARCH002, so the list can only shrink. A line that cannot be read, or a rule that names no ADR, is ARCH003.
//
// Copy this file to test/architecture/ of the package at the repository root (or of the app, in a repository whose
// root is no package); it needs only dart:io and the test library. In a Flutter package replace the import of
// package:test/test.dart with package:flutter_test/flutter_test.dart. Run it with `dart test test/architecture` or
// `flutter test test/architecture`. The root is ARCHITECTURE_REPOSITORY_ROOT when set, else the nearest folder above the
// current folder holding .git. Folders named build and those starting with '.' (.dart_tool, .git) are skipped.
import 'dart:io';

import 'package:test/test.dart';

const rulesFile = 'architecture-rules.txt';
const exceptionsFile = 'architecture-exceptions.txt';

final _ruleLine = RegExp(r'^forbid\s+(path|pkg):(\S+)\s*->\s*(\S+)\s*(?:#\s*(.*\S))?\s*$');
final _exceptionLine = RegExp(r'^(\S+)\s*->\s*(\S+)\s*(?:#.*)?$');
final _generated = RegExp(r'GENERATED CODE - DO NOT MODIFY BY HAND|Generated file\. Do not edit|DO NOT EDIT', caseSensitive: false);
final _pubspecName = RegExp(r'^name:\s*([A-Za-z0-9_]+)', multiLine: true);

void main() {
  test('every file keeps the architecture decisions', () {
    final root = _repositoryRoot();
    final problems = <String>[];
    final rules = _readRules(root, problems);
    final exceptions = _readExceptions(root, problems);
    final packages = <String, _Package?>{};

    for (final file in _dartFiles(Directory(root))) {
      final rel = _relative(root, file.path);
      final package = _packageOf(root, file.parent.path, packages);
      final uri = _uriOf(root, file.path, package);
      final applying = rules.where((r) => r.byPackage
          ? package != null && (package.name == r.from || (uri != null && _within(uri, 'package:${r.from}')))
          : rel.startsWith(r.from)).toList();
      if (applying.isEmpty) continue;
      final source = file.readAsStringSync();
      if (_generated.hasMatch(source.split('\n').take(5).join('\n'))) continue;
      final List<_Directive> directives;
      try {
        directives = _directives(source);
      } on FormatException catch (e) {
        problems.add('ARCH003 $rel cannot be read as Dart (${e.message}), so no rule can be checked in it');
        continue;
      }
      for (final d in directives) {
        final imported = _resolve(root, file.path, uri, d.uri, packages);
        for (final r in applying) {
          if (!_within(imported, r.target)) continue;
          final e = exceptions.where((e) => e.file == rel && e.target == imported).firstOrNull;
          if (e != null) {
            e.used = true;
            continue;
          }
          problems.add('ARCH001 $rel:${d.line} must not use $imported (${r.adr}; rule \'${r.text}\'). '
              'Fix the dependency; do not add an exception to make the test pass.');
        }
      }
    }
    for (final e in exceptions.where((e) => !e.used)) {
      problems.add("ARCH002 The exception '${e.text}' matches nothing any more: remove it from $exceptionsFile so the list only shrinks");
    }
    problems.sort();
    if (problems.isNotEmpty) fail(problems.join('\n'));
  });
}

class _Rule {
  _Rule(this.byPackage, this.from, this.target, this.adr, this.text);
  final bool byPackage;
  final String from, target, adr, text;
}

class _Exception {
  _Exception(this.file, this.target) : text = '$file -> $target';
  final String file, target, text;
  bool used = false;
}

class _Package {
  _Package(this.name, this.dir);
  final String name, dir;
}

class _Directive {
  _Directive(this.uri, this.line);
  final String uri;
  final int line;
}

List<_Rule> _readRules(String root, List<String> problems) {
  final file = File('$root/$rulesFile');
  if (!file.existsSync()) {
    problems.add('ARCH003 no $rulesFile at the repository root $root');
    return [];
  }
  final rules = <_Rule>[];
  for (final line in _lines(file.readAsStringSync())) {
    final m = _ruleLine.firstMatch(line);
    if (m == null) {
      problems.add("ARCH003 '$line' is not a rule: write 'forbid path:<folder/> -> <import URI>  # ADR-<n> <why>' or 'forbid pkg:<package> -> ...'");
    } else if (!(m[4] ?? '').toUpperCase().contains('ADR')) {
      problems.add("ARCH003 '$line' names no ADR after '#': every rule says which decision it enforces");
    } else {
      rules.add(_Rule(m[1] == 'pkg', m[2]!, m[3]!, m[4]!, 'forbid ${m[1]}:${m[2]} -> ${m[3]}'));
    }
  }
  return rules;
}

List<_Exception> _readExceptions(String root, List<String> problems) {
  final file = File('$root/$exceptionsFile');
  if (!file.existsSync()) return [];
  final exceptions = <_Exception>[];
  for (final line in _lines(file.readAsStringSync())) {
    final m = _exceptionLine.firstMatch(line);
    if (m == null) {
      problems.add("ARCH003 '$line' is not an exception: write '<file from the repository root> -> <import URI it uses>'");
      continue;
    }
    exceptions.add(_Exception(m[1]!, m[2]!));
  }
  return exceptions;
}

Iterable<String> _lines(String text) =>
    text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#'));

/// Whether [uri] is [target] or under it: package:shop covers package:shop/a.dart, package:shop/data/ covers
/// package:shop/data/db.dart, dart:io covers only dart:io.
bool _within(String uri, String target) {
  if (uri == target) return true;
  final prefix = target.endsWith('/') ? target : '$target/';
  return uri.startsWith(prefix);
}

Iterable<File> _dartFiles(Directory dir) sync* {
  final entries = dir.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));
  for (final entry in entries) {
    final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (entry is Directory) {
      if (name.startsWith('.') || name == 'build') continue;
      yield* _dartFiles(entry);
    } else if (entry is File && name.endsWith('.dart')) {
      yield entry;
    }
  }
}

/// The package a folder belongs to: the nearest pubspec.yaml at or above it, inside the repository.
_Package? _packageOf(String root, String dir, Map<String, _Package?> cache) {
  if (cache.containsKey(dir)) return cache[dir];
  final pubspec = File('$dir/pubspec.yaml');
  _Package? package;
  if (pubspec.existsSync()) {
    final m = _pubspecName.firstMatch(pubspec.readAsStringSync());
    package = m == null ? null : _Package(m[1]!, dir);
  } else if (dir != root && Directory(dir).parent.path != dir) {
    package = _packageOf(root, Directory(dir).parent.path, cache);
  }
  return cache[dir] = package;
}

/// The package: URI of a file under its package's lib/, else null.
String? _uriOf(String root, String path, _Package? package) {
  if (package == null || !path.startsWith('${package.dir}/lib/')) return null;
  return 'package:${package.name}/${path.substring(package.dir.length + 5)}';
}

/// An imported URI as it is matched: dart: and package: as written; a relative one as the package: URI it names when it
/// lands in a package's lib/, else as its path from the repository root.
String _resolve(String root, String path, String? fileUri, String imported, Map<String, _Package?> packages) {
  if (imported.startsWith('dart:') || imported.startsWith('package:')) return imported;
  if (fileUri != null) return Uri.parse(fileUri).resolve(imported).toString();
  final target = File.fromUri(File(path).uri.resolve(imported)).path;
  final package = _packageOf(root, File(target).parent.path, packages);
  return _uriOf(root, target, package) ?? _relative(root, target);
}

String _relative(String root, String path) => path.startsWith('$root/') ? path.substring(root.length + 1) : path;

/// The import and export directives of a Dart file, read from its start: directives come before every declaration.
List<_Directive> _directives(String source) {
  final directives = <_Directive>[];
  var i = 0;
  int lineAt(int offset) => '\n'.allMatches(source.substring(0, offset)).length + 1;
  void skipSpaceAndComments() {
    while (i < source.length) {
      if (source.startsWith('//', i) || (i == 0 && source.startsWith('#!'))) {
        final end = source.indexOf('\n', i);
        i = end < 0 ? source.length : end + 1;
      } else if (source.startsWith('/*', i)) {
        var depth = 0;
        do {
          if (source.startsWith('/*', i)) {
            depth++;
            i += 2;
          } else if (source.startsWith('*/', i)) {
            depth--;
            i += 2;
          } else if (i >= source.length) {
            throw const FormatException('an unclosed comment');
          } else {
            i++;
          }
        } while (depth > 0);
      } else if (source[i].trim().isEmpty) {
        i++;
      } else {
        return;
      }
    }
  }

  final word = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');
  while (true) {
    skipSpaceAndComments();
    if (i >= source.length) break;
    if (source[i] == '@') {
      // An annotation on the library directive: @Name, @a.b, @Name(...)
      i++;
      final m = word.matchAsPrefix(source, i);
      if (m == null) break;
      i = m.end;
      while (source.startsWith('.', i)) {
        i = (word.matchAsPrefix(source, i + 1)?.end) ?? i + 1;
      }
      skipSpaceAndComments();
      if (i < source.length && source[i] == '(') i = _skipBalanced(source, i);
      continue;
    }
    final m = word.matchAsPrefix(source, i);
    if (m == null || !const {'library', 'import', 'export', 'part'}.contains(m[0])) break;
    final keyword = m[0]!;
    i = m.end;
    // Read to the ';' that ends the directive, collecting its string literals (the URIs).
    final uris = <_Directive>[];
    while (true) {
      skipSpaceAndComments();
      if (i >= source.length) throw FormatException("a '$keyword' directive without ';'");
      final c = source[i];
      if (c == ';') {
        i++;
        break;
      }
      if (c == "'" || c == '"') {
        final end = source.indexOf(c, i + 1);
        if (end < 0) throw const FormatException('an unclosed string');
        uris.add(_Directive(source.substring(i + 1, end), lineAt(i)));
        i = end + 1;
      } else {
        i++;
      }
    }
    if (keyword == 'import' || keyword == 'export') directives.addAll(uris);
  }
  return directives;
}

int _skipBalanced(String source, int i) {
  var depth = 0;
  for (; i < source.length; i++) {
    final c = source[i];
    if (c == "'" || c == '"') {
      final end = source.indexOf(c, i + 1);
      if (end < 0) throw const FormatException('an unclosed string');
      i = end;
    } else if (c == '(') {
      depth++;
    } else if (c == ')' && --depth == 0) {
      return i + 1;
    }
  }
  throw const FormatException('an unclosed annotation');
}

String _repositoryRoot() {
  final fromEnvironment = Platform.environment['ARCHITECTURE_REPOSITORY_ROOT'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) return Directory(fromEnvironment).absolute.path;
  for (var dir = Directory.current.absolute; ; dir = dir.parent) {
    if (Directory('${dir.path}/.git').existsSync() || File('${dir.path}/.git').existsSync()) return dir.path;
    if (dir.parent.path == dir.path) {
      throw StateError('no repository root above ${Directory.current.path}; set ARCHITECTURE_REPOSITORY_ROOT');
    }
  }
}
