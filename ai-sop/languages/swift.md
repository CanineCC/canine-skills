# Swift (Swift Package Manager)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the build or the test run fails naming the decision, remove it, green). The snippets need a Swift 6.2 or later toolchain
(`@diagnose` was verified on 6.4); `swift --version` says which.

An Xcode app (iOS, macOS) keeps the same rules: put the code in local Swift packages (the app target a thin shell that
imports them), so everything below applies to the packages as written, and the app target gets the same settings as Xcode
build settings: `SWIFT_VERSION = 6`, `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`, SwiftLint as a build-tool plugin or a run
script phase, and the test targets in the scheme run by `xcodebuild test`.

### 1. The compiler itself
- **Modules as targets, `internal` by default.** Each part is its own SwiftPM target (a module). A declaration without an
  access level is `internal`: another module cannot see it (`cannot find 'postToLedger' in scope`). Make only the
  module's entry `public`; use `package` for what sibling modules of the same package may use and clients may not.
  `@testable import` only from the module's own test target.
- **A declared dependency is not a boundary.** SwiftPM does not stop a target from importing a module it does not declare:
  every module lands in one build folder, so `import ArgumentParser` in a target without that dependency compiles as soon
  as something else built it. "Module A must not use B" is the architecture rule below, never the dependency list alone.
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `Double`) becomes a type
  whose stored value is `internal`, made only by its own module:
  ```swift
  /// A member id: only `parse` makes one (ADR-0003 an id is never a bare string).
  public struct MemberID: Hashable, Sendable {
      let value: String
      public static func parse(_ text: String) -> MemberID? { text.isEmpty ? nil : MemberID(value: text) }
  }
  ```
  Passing a `String` is `cannot convert value of type 'String' to expected argument type 'MemberID'`; forging one in
  another module is `'MemberID' initializer is inaccessible due to 'internal' protection level`.
- **Swift 6 language mode and warnings as errors**, in `Package.swift` (tools version 6.2 or later):
  ```swift
  // ADR-0001 warnings are errors; ADR-0009 Swift 6 language mode, so a data race does not compile.
  let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]
  let package = Package(
      name: "Shop",
      targets: [
          .target(name: "Members", swiftSettings: strict),
          .target(name: "Orders", dependencies: ["Members"], swiftSettings: strict),
          .testTarget(name: "OrdersTests", dependencies: ["Orders"], swiftSettings: strict),
      ],
      swiftLanguageModes: [.v6]
  )
  ```
  Shared mutable state is then `var 'counter' is not concurrency-safe because it is nonisolated global shared mutable
  state`, and a deprecated call is an error. Never `unsafeFlags(["-warnings-as-errors"])`: a package with unsafe flags
  cannot be used as a dependency. On existing Swift 5 code, set `.swiftLanguageMode(.v6)` per target and widen it over
  time; record the targets not yet covered as the ADR's exceptions.

### 2. A linter rule set to fail
SwiftLint (MIT) with `--strict`, so every finding fails. Configure `.swiftlint.yml` at the package root:
```yaml
only_rules:                      # an existing repository: add rules one at a time, each with its red start handled
  - custom_rules
  - superfluous_disable_command  # a disable comment that disables nothing fails, so exemptions only shrink
  - blanket_disable_command      # a disable without a re-enable fails
  - invalid_swiftlint_command
included: [Sources, Tests]
custom_rules:
  no_date_now:
    name: "Time comes from the clock"
    regex: '\bDate\(\)|\bDate\.now\b'
    match_kinds: [identifier]    # code only: not comments or strings
    message: "ADR-0007 time comes from the Clock port"
    severity: error
```
Run `swiftlint lint --strict` in CI and before each commit. A breach reads
`error: Time comes from the clock Violation: ADR-0007 time comes from the Clock port (no_date_now)`.
- **Banned APIs** ("never `Date()`, use the clock", "never `print`, use the logger"): one custom rule per API, the ADR in
  `message`, `match_kinds: [identifier]` so a comment or a string does not trip it.
- **Installing it.** On macOS the release package or `brew install swiftlint`. On Linux custom rules need SourceKit:
  `swiftlint-static` from the release cannot load it and skips custom rules with only a warning, exit status 0 (with
  `match_kinds` it aborts), so never use it for these rules. Use the release's dynamic `swiftlint` where its libraries
  load (it needs `libxml2.so.2`), else build the release tag with the toolchain
  (`swift build -c release --product swiftlint`), and point it at the toolchain's SourceKit:
  `export LINUX_SOURCEKIT_LIB_PATH=<toolchain>/usr/lib`. Run `swiftlint lint --strict` once on a planted breach to see
  it fail before trusting it.
- **"This part must not import that"**: the architecture rule below, which has a shrink-only exceptions list. Do not
  express it a second time as a custom rule.
- **Formatting**: `swift format lint --strict` (swift-format ships with the toolchain); it has no rule for banned APIs.

### 3. An architecture test
For rules over a whole layer that are not about imports (every view model is `final`, every handler inherits
`BaseHandler`, every public function of a module is `async`): Harmonize (Apache-2.0, maintained; it builds swift-syntax,
so the first build takes minutes), lint rules written as tests over the parsed code. Add
`.package(url: "https://github.com/perrystreetsoftware/Harmonize.git", from: "1.3.0")`, the product `Harmonize` to a
test target, and an empty `.harmonize.yaml` at the repository root (it marks the root). In Swift 6 language mode build
the `Rule` inside the test: it is not `Sendable`, so a global `let rule` does not compile.
```swift
import Harmonize
import Testing

@Test func viewModelsAreFinal() {
    let rule = Rule(id: "ADR-0012", description: "View models are final.",
                    rationale: "ADR-0012 a view model is composed, never subclassed.", fixHint: "Declare it `final class`.")
    Harmonize.productionCode().classes()
        .withNameEndingWith("ViewModel")
        .assertTrue(rule: rule, baseline: ["LegacyViewModel"]) { $0.hasModifier(.final) }
}
```
A breach prints the rule (`RULE: View models are final.` `WHY: ADR-0012 ...`) at the declaration. Today's breaches go
in `baseline:`, one declaration name (or file name) each: an entry that now keeps the rule fails (`Stale baseline
entry`), and so does one that matches nothing (`no longer match any element`), so the list only shrinks. Import rules
between modules belong to the architecture rule below.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable package with no fixed release.** SwiftPM has no audit of its own. osv-scanner (Apache-2.0) reads
  `Package.resolved`; ignore that one advisory by its id in `osv-scanner.toml` next to it, with the reason:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-w3f6-pc54-gfw7"
  reason = "swift-nio-http2 is pinned by <package>; no release of it takes the fix yet; check again at the next upgrade"
  ```
  osv-scanner only prints an ignore that matches nothing any more and still passes, so fail on it yourself:
  ```sh
  osv-scanner scan source -L Package.resolved > osv.txt; status=$?
  cat osv.txt
  if grep -q 'has unused ignores' osv.txt; then echo 'an ignore in osv-scanner.toml matches nothing any more: remove it'; exit 1; fi
  exit $status
  ```
  Where a fixed release exists, take it (`swift package update <package>`) instead. Never drop the scan, run it with
  `|| true`, ignore a whole package, or set an `ignoreUntil` far ahead.
- **A compiler warning in one place** (warnings are errors): `@diagnose(<group>, as: warning)` on that one declaration,
  with the reason in a comment above it. The group is the name in brackets at the end of the warning
  (`[DeprecatedDeclaration]`):
  ```swift
  // ADR-0006: the importer still calls findByName until it is replaced.
  @diagnose(DeprecatedDeclaration, as: warning)
  public func importLegacy() -> String { findByName("m-1") }
  ```
  The call still shows as a warning in every build and every other call stays an error. The compiler does not report a
  `@diagnose` that no longer matches anything, so the architecture test (below) holds the list: each annotation is one
  line of `diagnose-exemptions.txt` at the repository root, with its reason,
  `Sources/Importer/Legacy.swift -> DeprecatedDeclaration   # ADR-0006 the importer calls findByName until it is replaced`.
  An annotation the list does not hold fails (`DIAG001 <file>:<line> exempts the warning group ...`), a line that
  matches no annotation fails (`DIAG002 ... matches no @diagnose any more`), and a line without a reason after `#`
  fails (`DIAG003`), so the list only shrinks. Two annotations of one group in one file need two lines. Never
  `.treatWarning("<group>", as: .warning)` in `Package.swift`, never remove `.treatAllWarnings(as: .error)`, never
  `-suppress-warnings`: each lets the whole class through. Where the toolchain refuses `@diagnose`, there is no
  per-declaration exemption: fix the line.
- **A SwiftLint finding in one place:** `// swiftlint:disable:next <rule>` on the line above it, with the reason in a
  comment above that. With `superfluous_disable_command` a disable that no longer suppresses anything fails, and with
  `blanket_disable_command` a `// swiftlint:disable <rule>` for the rest of the file fails. Never `disabled_rules`, an
  `excluded:` path, `severity: warning` on the rule, `--lenient`, or dropping `--strict`.
- **A failing test:** in Swift Testing, wrap the failing part in
  `withKnownIssue("<the question for the person>") { ... }`: the test passes while the issue happens and fails with
  `Known issue was not recorded` once it is gone, so the exemption only shrinks. A test that cannot run at all (it
  crashes the process) gets `@Test(.disabled("<reason and the question>"))`. In XCTest, `throw XCTSkip("<reason>")` as
  the first line of that one test. Never `--skip` or a `--filter` in the CI command, never a test target removed from
  `Package.swift`.

## The architecture rule

`swift/Architecture/ArchitectureTests.swift` makes "files under path P (or in module M) must not use X" a failing test
with the ADR in the message. It uses Foundation and Swift Testing only and runs with the other tests (`swift test`).

1. Copy `swift/Architecture/ArchitectureTests.swift` to `Tests/ArchitectureTests/` in the package at the repository root
   and add `.testTarget(name: "ArchitectureTests")` to `Package.swift` (no dependencies). Where the root has
   `Package@swift-<version>.swift` files, the toolchain reads the newest one that fits it instead of `Package.swift`: add
   the target there too. It checks every `.swift` file under the repository root, test files included, skipping folders
   starting with `.` (`.build`, `.swiftpm`), `Pods`, `Carthage`, `DerivedData`, `node_modules`, and generated files (a
   `// Code generated ... DO NOT EDIT.` line). The root is `ARCHITECTURE_REPOSITORY_ROOT` when set, else the nearest
   folder above the test holding `.git`.
2. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:Sources/Domain/ -> Store                    # ADR-0002 the domain knows nothing of how it is stored
   forbid module:Domain -> Foundation.FileManager          # ADR-0002 the domain knows nothing of how it is stored
   forbid module:ShopSpecs -> ShopStore                    # ADR-0011 scenarios use only the public entry
   ```
   `path:` matches files by their path from the repository root, `module:` by the module the file belongs to (the folder
   right under `Sources/`, `Tests/` or `Plugins/` of the nearest folder holding `Package.swift`; a target with a custom
   `path:` in `Package.swift` is matched with `path:`). The right-hand side is a module (`Store`: any import of it,
   `@testable`, with an access level, `import struct Store.Row`, inside `#if canImport`), or a module and a type
   (`Foundation.FileManager`: the type named in the code of a file that imports the module, or spelt out in full;
   comments and string literals are not code). A breach names file and line:
   `ARCH001 Sources/Domain/Order.swift:3 must not use Store (ADR-0002 ...)`. A line that cannot be read, or names no ADR,
   is `ARCH003`.
3. Run `swift test --filter everyFileKeepsTheArchitectureDecisions`. Today's breaches fail. Turn them into the baseline in
   one line, then run again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     swift test --filter everyFileKeepsTheArchitectureDecisions 2>&1 | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one right-hand side: another module or type used by that file still fails, and so does
   the same one in another file. An exception that matches nothing any more is `ARCH002`, so the list can only shrink.
4. Prove it bites: add a file under a forbidden path that uses a forbidden module or type (fails with `ARCH001` and the
   ADR), delete it (green); add a line to the exceptions for a file and module that are not used (`ARCH002`), delete it
   (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `Tests/ArchitectureTests/ArchitectureTests.swift`; exceptions: <count>``.
6. The same file's second test, `everyCompilerWarningExemptionIsListed`, holds `diagnose-exemptions.txt` (see "A build
   red before the setup"). With no `@diagnose` in the code and no list file it passes.

It reads the text, not the types: a type reached through another module's `@_exported import`, without importing its own
module, is seen only when spelt out in full. Forbid the re-exporting module too.

## The ADR meta-check

`swift/Architecture/AdrsAreEnforcedTests.swift` goes next to the architecture rule (`Tests/ArchitectureTests/`; set
`adrFolder` at its top). It reads every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`,
`**Status**: Accepted`, a `## Status` heading with the value on the next line, a table row `| **Status** | Accepted |`,
`status:` in front matter); an ADR whose status cannot be read fails. For an accepted ADR it takes the lines under its
"## Enforced by", or, for an adopted ADR kept in its own format, under `## <its file name>` in the register
`enforced-by.md` in the ADR folder, and fails when there is no line, a line has an unknown kind, a line names a file that
does not exist (the first path in backticks; `path:line` and `path#Name` are read as `path`), or a `review-only` line
gives no reason. `README.md`, `template*` and the register are not ADRs. Proposed and superseded ADRs are not checked.
The root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder above the test holding `.git`. Prove it bites: set
one accepted ADR's only enforcement line to a file that does not exist, run
`swift test --filter everyAcceptedDecisionNamesAnEnforcementThatExists` (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | Swift Testing (`import Testing`, `@Test`), in the toolchain since Swift 6 on Linux, macOS and Windows; XCTest where the repository already has it (both run under `swift test`) | Plain functions and structs, a new suite instance per test, display names and `arguments:` built in, no package to add. Apache-2.0 with the runtime exception |
| Assertions | `#expect(a == b)`, `#require` to stop the test, `Issue.record` | A failure shows the expression and the value of each side. Nimble (Apache-2.0) only where the repository already uses Quick and Nimble |
| Test doubles | Hand-written fakes behind a protocol the code owns; Mockolo (Apache-2.0) where a generated mock is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). A protocol and a fake struct are plain code a model reads at a glance |
| HTTP seam, inbound | The server framework's in-process tester: Vapor's `VaporTesting` (`app.testing().test(.GET, "orders")`, MIT), Hummingbird's `app.test(.router)` (Apache-2.0) | Drives the real routing, middleware and encoding without a port |
| HTTP seam, outbound | A `URLProtocol` subclass in `URLSessionConfiguration.protocolClasses` (on Linux from `FoundationNetworking`), or a local server as the remote, its URL given to the client under test | The test sees what was sent and fails on an unexpected request; no library |
| Database seam | The real database engine in a container started before the tests (`docker run` or a compose file in CI), its URL in an environment variable; for an SQLite app, SQLite itself in a temporary file | An in-memory stand-in passes queries the real database rejects. On a developer machine, Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright through the front end's own TypeScript for a web UI; XCUITest (in Xcode) for an iOS or macOS app's screens | One browser tool for every language in the repository; XCUITest is the only maintained UI driver for Apple apps |

No common pick here carries a commercial-licence trap except Docker Desktop above; check any GPL package before it is
linked into a distributed app.

Red-green: `swift test --filter <functionName>` runs one test (`--filter` matches the test's id,
`<Module>.<Suite>/<function>(...)`, never its display name); in Xcode, `xcodebuild test -scheme <Scheme>
-only-testing:<Target>/<Suite>/<function>()`. See it fail on an assertion (not a compile error) before writing the code.

## Specification by example

Plain Swift Testing, no Gherkin runner: the spec's examples are the text people read, and the meta-check ties each one to
its test. The layout is the standard ADR "how tests are organised"; in Swift:

| Spec | Swift Testing |
|---|---|
| Feature | a folder in the one specs test target, named as its spec: `Tests/ShopSpecs/OrderCancellation/` for `docs/specs/order-cancellation.md` (`order-cancellation` and `order_cancellation` are read the same) |
| Rule | an optional sub-folder |
| Background (the shared Given) | a `struct` suite whose stored properties or `init()` set up the Given; Swift Testing makes a new instance for each test |
| Scenario | a `@Test` function |
| Scenario outline | `@Test("ORD-3 ...", arguments: [...])` with one parameter per column |
| Example id | the start of the test's display name: `@Test("ORD-1 a paid, unshipped order that is cancelled is refunded in full")` |

The display name shows in every test report next to its result; it needs no code beyond the attribute every test has:
```swift
import Shop
import Testing

/// The Given: a paid, unshipped order.
struct APaidUnshippedOrder {
    let order = Order.paid(amount: 100)

    @Test("ORD-1 a paid, unshipped order that is cancelled is refunded in full")
    func cancelledIsRefundedInFull() throws {
        #expect(try order.cancel().refund == 100)
    }
}
```
`grep -rn '"ORD-1 ' Tests` finds the scenario; `swift test --filter cancelledIsRefundedInFull` runs it.

The specs see only the public entry of the system (its API or application module), never its internals or the database:
the specs target depends on that one target, without `@testable` (the meta-check refuses it), so only `public`
declarations are visible. A declared dependency is not a boundary in SwiftPM (see rung 1): add a line to
`architecture-rules.txt` for each module the specs must not reach, such as
`forbid module:ShopSpecs -> ShopStore  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. A test target `<Product>Specs` (`Tests/<Product>Specs/`) with the public entry as its only dependency, one folder per
   feature under it.
2. `swift/Specs/SpecsMatchTheirExamplesTests.swift` into the root of that target (set `specFolder`). It reads every
   `.swift` file under its own folder and fails when an example of an `Agreed` spec has no scenario, a scenario's id is
   in no spec, two scenarios prove one example, a scenario sits in another feature's folder, or a spec with open
   questions is `Agreed` or already has scenarios. The root for the specs is `SPEC_REPOSITORY_ROOT` when set, else the
   nearest folder above it holding `.git`.
3. The same test holds the layout: a `@Test` in the target whose display name does not start with an example id
   (`ORD-1`, upper case, a hyphen, a number), or holds two, fails, and so do a test directly in the target's root rather
   than in a feature folder, an `import XCTest` and a `@testable import`. Only `specsMatchTheirExamples` itself is exempt.
4. Prove each bites: a scenario without an id (fails naming the file and function); one directly in the target's root
   (fails, outside a feature folder); an example added to an agreed spec with no scenario (fails naming the example);
   then remove each.
