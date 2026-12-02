# Dart (pub, Dart and Flutter)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

Everything here holds for a plain Dart package and for a Flutter app; where the commands differ, `dart <cmd>` is
`flutter <cmd>` in a Flutter package (`flutter analyze`, `flutter test`, `flutter pub get`).

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the analysis or the test run fails naming the decision, remove it, green). In Dart the type checker is the analyzer:
`dart analyze` reports type errors the compiler also refuses, and a few (strict casts, raw types) only it reports, so
`dart analyze --fatal-infos` runs in CI and before each commit, as a gate, next to the tests.

### 1. The compiler and the type checker
- **Library privacy.** A name starting with `_` is invisible outside its library. Keep helpers, fields and constructors
  private; export only the package's entry.
- **`lib/src`.** Code under a package's `lib/src/` is its implementation: other packages import only the libraries
  directly in `lib/` (`package:billing/billing.dart`, which `export`s what is public). Split a repository into packages
  with a pub workspace (Dart 3.6 and later: a root `pubspec.yaml` with `workspace: [packages/billing, app]`, each member
  with `resolution: workspace`), so a part's internals sit in its own `lib/src/` and each package names what it depends
  on. With the two rules below set to error, reaching into another package's `lib/src` or importing a package that is not
  in the importer's `pubspec.yaml` fails `dart analyze` (the compiler alone accepts both: a workspace shares one package
  configuration).
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `double`) becomes a type.
  An extension type costs nothing at run time; a private constructor makes `parse` the only way to make one:
  ```dart
  /// A member id; only parse makes one (ADR-0003 an id is never a bare string).
  extension type const MemberId._(String value) {
    factory MemberId.parse(String s) => MemberId._(s); // validate here
  }
  ```
  Passing a `String` where a `MemberId` is wanted is then `The argument type 'String' can't be assigned to the parameter
  type 'MemberId'`, and `MemberId._('x')` outside the library is `doesn't have a constructor named '_'`. For a closed set
  use a `sealed class` (a `switch` that misses a case does not compile); for "nobody outside implements this", `final`
  or `base` class modifiers.
- **Strict modes and lints as errors**, in `analysis_options.yaml` at the root of the package or workspace:
  ```yaml
  include: package:lints/recommended.yaml    # Flutter: package:flutter_lints/flutter.yaml
  analyzer:
    language:
      strict-casts: true        # no implicit cast from dynamic
      strict-inference: true    # no type silently inferred as dynamic
      strict-raw-types: true    # no List without its type argument
    errors:
      implementation_imports: error          # no import of another package's lib/src
      depend_on_referenced_packages: error   # no import of a package missing from pubspec.yaml
      unnecessary_ignore: error              # an // ignore: that suppresses nothing fails
  linter:
    rules:
      - unnecessary_ignore
  ```
  `dart analyze` fails on errors and warnings; `--fatal-infos` makes every other lint fail too.

### 2. A rule set to fail: banned APIs
"Never `DateTime.now()`, use the clock", "never `HttpClient`, use the API client": the template `dart/banned_apis/` is an
analyzer plugin (the analyzer's own plugin system, Dart 3.10 and later; `analysis_server_plugin` and `analyzer` are
BSD-3-Clause, by the Dart team). `dart analyze`, `flutter analyze` and the IDE report each use as an error naming the ADR.
1. Copy `dart/banned_apis/` to `tools/banned_apis/` and run `dart pub get` in it once (it is a package of its own, and
   the analyzer reads its source with the rest of the repository).
2. Enable it in the `analysis_options.yaml` at the root of the package or workspace (plugins are read only from that
   file, not from nested ones):
   ```yaml
   plugins:
     banned_apis:
       path: tools/banned_apis
   ```
3. List the APIs in `banned` at the top of `tools/banned_apis/lib/main.dart`, each with its ADR:
   ```dart
   const banned = <String, String>{
     'dart:core::DateTime.now': 'ADR-0007 time comes from the Clock port',
     'dart:io::HttpClient': 'ADR-0008 HTTP goes through the ApiClient',
     'package:http::get': 'ADR-0008 HTTP goes through the ApiClient',
   };
   ```
   The key is `<library>::<name>`: `dart:io` for the SDK, `package:<name>` for a package; the name is a top-level
   function or class (a class bans its type and constructors) or `Class.member`. Uses are found by the resolved element,
   so an import prefix or a tear-off (`final now = DateTime.now;`) does not hide them. The report reads
   `'DateTime.now' is banned: ADR-0007 time comes from the Clock port.`
4. Run `dart analyze`. The first run after a change of `plugins:` builds the plugin (about a minute); prove each entry
   bites by planting one use.

A package banned everywhere ("never `package:dio`") and "this part must not import that" belong to the architecture rule
below, which has a shrink-only exceptions list. DCM (Dart Code Metrics) has the same rules but is commercial; its free
fork `dart_code_linter` (MIT) matches names as text, so an import prefix hides a use. `custom_lint` has had no release
since 2025 and is replaced by the plugin system above.

### 3. An architecture test
For rules over a whole layer that are not about imports (every repository implements its port, every use case has one
public method `call`): a plain test with the ADR in its name and failure message, reading the code with `dart:io` and
regular expressions, or with `package:analyzer`'s `parseFile` for syntax. Import rules between parts belong to the
architecture rule below.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable package with no fixed release.** `dart pub get` prints advisories but never fails, and pubspec's
  `ignored_advisories:` only hides them, so the gate is OSV-Scanner (Apache-2.0; the release binary for the platform,
  checked against the published SHA256SUMS) with the template `dart/check-advisories.sh` at the root, run on the
  resolved versions: `sh check-advisories.sh -L pubspec.lock` (a workspace has one lock file at its root). Each
  exemption is one advisory id in `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-4rgh-jx4f-qfcq"
  effectiveUntil = 2027-03-01
  reason = "http 0.13.2: no header value comes from outside; 0.13.3 needs <x>. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id; after `effectiveUntil` it fails again. OSV-Scanner only warns about an
  ignore that no longer matches (after the upgrade); the template makes that fail, so the list only shrinks. Where a fixed
  release exists, take it (`dart pub upgrade <package>`, or a `dependency_overrides` pin for a transitive one, with a
  comment) instead. Never drop the step, ignore by package, or run it with `|| true`.
- **An analyzer diagnostic in one place:** `// ignore: <code> // <why>` at the end of that line (or alone on the line
  before). With `unnecessary_ignore: error` an ignore that suppresses nothing fails. Never `// ignore_for_file:`, a rule
  set to `ignore` or removed under `analyzer: errors:` or `linter: rules:`, a path added to `analyzer: exclude:` (keep it
  to generated and build output), or `dart analyze` without `--fatal-infos`.
- **A banned API in one place:** `// ignore: banned_apis/banned_api // <why>` on that line. The plugin fails an ignore of
  its rule that suppresses nothing (`stale_banned_api_ignore`; the analyzer's `unnecessary_ignore` does not see plugin
  diagnostics) and any `ignore_for_file` of it. Never remove the entry from `banned` or the plugin from `plugins:`.
- **An architecture rule:** today's breaches go into `architecture-exceptions.txt` (below), one line per file and URI.
- **A failing test:** `skip: '<why; the question for the person>'` on that one `test(...)`. Never `@Skip` on a file,
  `--exclude-tags` or `--name` filters in the CI command, a `dart_test.yaml` that skips a tag, or a renamed file
  (a file not ending in `_test.dart` is silently not run).

## The architecture rule

`dart/architecture/architecture_test.dart` makes "files under path P (or in package P) must not use X" a failing test
with the ADR in the message. It needs only `dart:io` and the test library, works in a single package, a pub workspace and
a Flutter app, and runs with the other tests.

1. Copy it to `test/architecture/` of the package at the repository root (in a workspace whose root is no package, or
   an app in a sub-folder, of the app: `app/test/architecture/`). In a Flutter package without `test` in its
   `dev_dependencies`, change its import `package:test/test.dart` to `package:flutter_test/flutter_test.dart`. It checks
   every `.dart` file under the repository root, tests included, skipping `build/`, folders starting with `.`, and
   generated files (a `GENERATED CODE - DO NOT MODIFY BY HAND` or `Generated file. Do not edit.` header). The root is
   `ARCHITECTURE_REPOSITORY_ROOT` when set, else the nearest folder above the test run's folder holding `.git`.
2. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:lib/domain/ -> package:shop/data/          # ADR-0002 the domain knows nothing of how it is stored
   forbid path:lib/domain/ -> package:flutter             # ADR-0003 the domain is plain Dart
   forbid path:packages/ -> package:shop_app              # ADR-0004 the shared packages never depend on the app
   forbid pkg:billing -> dart:io                          # ADR-0005 billing never touches files or processes
   ```
   `path:` matches files by their path from the repository root (`app/lib/model/` in a workspace). `pkg:<name>` matches
   every file of the package of that name in its `pubspec.yaml`; `pkg:<name>/src/ledger/` the libraries under that folder
   of its `lib/`. The right-hand side is an import URI: `dart:io`, `package:dio` (every library of the package),
   `package:shop/data/` (every library under `lib/data/`), or one library. A use is an `import` or `export`, deferred and
   conditional ones included; a relative import in `lib/` is read as the `package:` URI it names. A breach names file and
   line: `ARCH001 lib/domain/order.dart:3 must not use package:shop/data/db.dart (ADR-0002 ...; rule '...')`. A line that
   cannot be read, or names no ADR, is `ARCH003`.
3. Run `dart test test/architecture/architecture_test.dart`. Today's breaches fail. Turn them into the baseline in one
   line (from the package holding the test), then run again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     dart test test/architecture/architecture_test.dart 2>&1 \
       | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > "$(git rev-parse --show-toplevel)/architecture-exceptions.txt"
   ```
   An exception is one file and one imported URI: another URI imported by that file still fails, and so does the same URI
   in another file. An exception that matches nothing any more is `ARCH002`, so the list can only shrink.
4. Prove it bites: add a file under a forbidden path that imports a forbidden URI (fails with `ARCH001` and the ADR),
   delete it (green); add a line to the exceptions for a file and URI that are not imported (`ARCH002`), delete it
   (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `test/architecture/architecture_test.dart`; exceptions: <count>``.

It reads imports, not types: a value of a forbidden library's type handed over by another library is not seen. Forbid
the library that hands it out too, or move the forbidden code under a package's `lib/src/`, which
`implementation_imports` guards.

## The ADR meta-check

`dart/architecture/adrs_are_enforced_test.dart` goes next to the architecture rule (`test/architecture/`; set
`adrFolder` at its top; the same import swap in a Flutter package without `test`). It reads every ADR's status in any
common form (`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`, a `## Status` heading with the value on
the next line, a table row `| **Status** | Accepted |`, `status:` in front matter); an ADR whose status cannot be read
fails. For an accepted ADR it takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format,
under `## <its file name>` in the register `enforced-by.md` in the ADR folder, and fails when there is no line, a line has
an unknown kind, a line names a file that does not exist (the first path in backticks; `path:line` and `path#Name` are
read as `path`), or a `review-only` line gives no reason. `README.md`, `template*` and the register are not ADRs.
Proposed and superseded ADRs are not checked. The root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder above
the test run's folder holding `.git`. Prove it bites: set one accepted ADR's only enforcement line to a file that does
not exist, run `dart test test/architecture/adrs_are_enforced_test.dart` (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | package:test (BSD-3-Clause, the Dart team's); flutter_test (in the Flutter SDK) for widgets, `testWidgets` with `WidgetTester` | Plain functions and closures, one test runs from the command line, what every Dart tool reads. A widget test renders the real widget tree in process, no device |
| Assertions | `expect(actual, matcher)` with the matchers of package:test (`equals`, `throwsA(isA<StateError>())`, `containsAll`) | The message shows expected and actual and, for collections, where they differ. package:checks (BSD-3-Clause) reads well but is a 0.x labs package: use it only where the repository has it |
| Test doubles | Hand-written fakes implementing the port (`class FakeClock implements Clock`); mocktail (MIT) where a mock is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). mocktail needs no code generation; mockito (Apache-2.0) needs `build_runner` and generated files to stay in step. For time, package:clock and fake_async (both Apache-2.0, Dart team) |
| HTTP seam, outbound | `MockClient` from package:http (`package:http/testing.dart`), the real client code given that `Client` | The test sees each request and answers it, no network, no library; for dio, an `HttpClientAdapter` fake of a few lines |
| HTTP seam, inbound | A shelf server's `Handler` called in process: `await handler(Request('GET', Uri.parse('http://localhost/orders')))` | Drives the real routing, middleware and encoding without a socket |
| Database seam | The real engine. On the device: sqflite_common_ffi (BSD-2-Clause) runs the real SQLite in the test process (`sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;`). On a server: the real PostgreSQL, started by the CI service or a compose file, its URL in an environment variable the test requires (it fails, never skips, when it is missing) | An in-memory substitute passes queries the real database rejects. Testcontainers for Dart exists but is not mature (single maintainers, few users): check again before relying on it. Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser and device | Widget tests first; for end-to-end in a Flutter app, `integration_test` (in the Flutter SDK, `flutter test integration_test`); Patrol (Apache-2.0, LeanCode) where native dialogs and permissions are in the path; for a Dart web server's pages, Playwright through TypeScript | Widget tests need no device and run in seconds. Flutter web draws to a canvas, so a browser tool sees little without the semantics tree; drive the app with Flutter's own tools |

No common pick here carries a commercial-licence trap except Docker Desktop above and DCM (rung 2).

Red-green: `dart test test/orders/cancel_test.dart --plain-name 'ORD-1:'` runs one test (`flutter test <file>
--plain-name '<name>'` in Flutter; `--name` takes a regular expression); see it fail on an assertion (not a compile error)
before writing the code.

## Specification by example

Plain tests in package:test or flutter_test, no Gherkin runner, unless people who do not read Dart write the scenarios
(then bdd_widget_test, MIT, generates widget tests from `.feature` files). The layout is the standard ADR "how tests are
organised"; in Dart:

| Spec | Dart |
|---|---|
| Feature | a folder in the one specs folder `test/specs/`, named as its spec: `test/specs/order_cancellation/` for `docs/specs/order-cancellation.md` (`order-cancellation` and `OrderCancellation` are read the same) |
| Rule | an optional `group('rule: ...', ...)` or sub-folder |
| Background (the shared Given) | a function in the feature folder each scenario calls first (`Order aPaidUnshippedOrder()`), or `setUp` in the file |
| Scenario | one `test(...)` or `testWidgets(...)` |
| Scenario outline | one call inside a loop over the rows, each row in the description: `for (final r in rows) test('ORD-2: cancelling twice refunds once (${r.paid})', ...)` |
| Example id | the fixed prefix `ORD-1: ` at the start of the description |

package:test tags must be declared in `dart_test.yaml` and do not show in failure output; a description prefix needs
nothing, shows in every report and failure, and `--plain-name 'ORD-1:'` runs that one scenario:
```dart
test('ORD-1: a paid, unshipped order that is cancelled is refunded in full', () {
  expect(cancel(aPaidUnshippedOrder()).refunded, Money.of(100));
});
```
The description is a plain string literal (interpolation after the id is fine).

The specs import only the public entry of the system (its application layer or API), never its internals or the
database. In a workspace, put the specs in a package of their own (`specs/`, with `test/specs/` inside) that depends only
on the entry package, whose internals sit in `lib/src/`: `implementation_imports: error` then refuses a reach-in. In a
single package, add a line to `architecture-rules.txt`:
`forbid path:test/specs/ -> package:shop/data/  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. A folder `test/specs/` in the package that holds the scenarios, one folder per feature under it.
2. `dart/specs/specs_match_their_examples_test.dart` into `test/specs/` (set `specFolder`, and `scenarioFolder` if the
   scenarios are elsewhere; the same import swap in a Flutter package without `test`). It reads the test files (it does
   not run them) and fails when an example of an `Agreed` spec has no scenario, a scenario's id is in no spec, two
   scenarios prove one example, a scenario sits in another feature's folder, or a spec with open questions is `Agreed` or
   already has scenarios. The root for the specs is `SPEC_REPOSITORY_ROOT` when set, else the nearest folder above the
   test run's folder holding `.git`; the scenario folder is read from the package the tests run in.
3. The same test holds the layout: a `test(` or `testWidgets(` call under `test/specs/` whose description does not start
   with `<ID>: ` (`ord-1:`, a missing id, a description that is not a string literal) fails it, and so does one in a file
   directly in `test/specs/` rather than in a feature folder. Only the meta-check's own file is exempt. Add a name to
   `scenarioCalls` at its top if the repository wraps `test` (Patrol's `patrolTest`).
4. Prove each bites: a scenario without an id (fails, "does not start with its example id"); a test file directly in
   `test/specs/` (fails, "outside a feature folder"); an example added to an agreed spec with no scenario (fails naming
   the example); then remove each.
