# Scala (sbt)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

Everything here works on Scala 3 (3.3 LTS and later) and Scala 2.13, built with sbt 1.x on JDK 17 or newer. Where the two
differ, both are given. The checks over compiled classes and the meta-checks are plain munit suites in Scala source that
compile on both.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
build or test fails naming the decision, remove it, green).

### 1. The compiler itself
- **Layers as sbt subprojects.** A layer that must not know another is its own subproject without a `dependsOn` on it: a
  breach does not compile. The strongest and cheapest rule there is. `dependsOn` is transitive (a module sees what its
  dependencies see), so keep the architecture test (rung 3) for boundaries two steps apart. Lock module dependencies with
  `lock-boundaries`.
- **Visibility.** `private[pkg]` (qualified access) for everything outside a package's public entry: `private[orders]`
  is visible in `orders` and below, nowhere else. `final` case classes by default; `sealed` traits where the set of
  implementations is a design point (the compiler then checks every match is exhaustive).
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `Double`) becomes a type.
  Scala 3: an opaque type, no cost at run time and no way to pass a raw `String` outside its file:
  ```scala
  object ids:
    opaque type MemberId = String
    object MemberId:
      def parse(s: String): Either[String, MemberId] = Either.cond(s.nonEmpty, s, "empty member id")
  ```
  Scala 2.13: a value class, `final class MemberId private (val value: String) extends AnyVal`, with a `parse` in its
  companion (not a case class: its `apply` and `copy` would stay public and take any `String`).
- **Warnings as errors**, with unused code and unused suppressions reported:
  ```scala
  // build.sbt
  ThisBuild / scalacOptions ++= Seq("-deprecation", "-feature", "-Werror") ++
    (if (scalaBinaryVersion.value == "3") Seq("-Wunused:all") else Seq("-Xlint", "-Wunused"))
  ```
  `-Wunused:all` (Scala 3) and `-Wunused` (2.13) include `-Wunused:nowarn`: an `@nowarn` that suppresses nothing fails
  the build (see "A build red before the setup"). On an existing code base that does not compile clean yet, start with
  `-Werror` and `-Wunused:nowarn` only and add the rest module by module.

### 2. A compiler plugin set to error
- **Language features an ADR forbids** (`null`, `var`, `asInstanceOf`, `return`, and the rest of its list of warts):
  WartRemover (Apache 2.0), a compiler plugin for Scala 2.13 and 3. Scala 3: report the warts as warnings, which
  `-Werror` turns into errors, so the per-site exemption is an `@nowarn` that fails when stale:
  ```scala
  // project/plugins.sbt
  addSbtPlugin("org.wartremover" % "sbt-wartremover" % "3.6.3")
  // build.sbt, Scala 3
  Compile / compile / wartremoverWarnings ++= Seq(Wart.Null, Wart.Var, Wart.AsInstanceOf, Wart.Return)
  // build.sbt, Scala 2.13
  Compile / compile / wartremoverErrors ++= Seq(Wart.Null, Wart.Var, Wart.AsInstanceOf, Wart.Return)
  ```
  A breach fails with `[wartremover:Null] null is disabled`. Scala 2.13 does not route the plugin's warnings through
  `@nowarn`, so it uses `wartremoverErrors`. `Compile / compile /` applies the list to the main code only; add
  `Test / compile /` if the ADR covers tests.
- **Banned APIs** ("never `LocalDateTime.now()`, use the clock", "never `Await.result` outside `main`") by symbol: Scala has
  no maintained compiler plugin that bans a method by name with a message. Write it as an ArchUnit rule over the compiled
  classes (rung 3, the same test and baseline as the other rules):
  ```scala
  noClasses().should().callMethod(classOf[java.time.LocalDateTime], "now")
    .because("ADR-0003 time comes from the injected java.time.Clock"),
  ```
  A method of a Scala `object` is called on its module class: name the class as a string,
  `.callMethod("scala.concurrent.Await$", "result", "scala.concurrent.Awaitable", "scala.concurrent.duration.Duration")`.

### 3. An architecture test
ArchUnit (Apache 2.0) over the compiled classes, in a test project that has every module on its classpath: dependency
rules between packages, layers (`layeredArchitecture()`, `onionArchitecture()`), banned calls, naming ("every class
implementing `Handler` lives in `..handlers..`"). It reads bytecode, so a dependency counts however it is written: an
import, a wildcard import, an inferred type, an implicit. Template and setup in "The architecture rule".

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a munit test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class:
- **A vulnerable dependency with no fixed release**: OSV-Scanner (Apache 2.0, no API key; install the release binary for
  the platform from the project's GitHub releases and check it against the published SHA256SUMS) over a CycloneDX SBOM
  that sbt writes, with the template `scala/check-advisories.sh` at the root. sbt-sbom (MIT) writes the SBOM:
  ```scala
  // project/plugins.sbt
  addSbtPlugin("com.github.sbt" % "sbt-sbom" % "0.7.0")
  // build.sbt: in the settings of every module (a file name OSV-Scanner recognises; `ThisBuild /` is ignored)
  bomFileName := "bom.json"
  ```
  ```
  sbt makeBom
  sh check-advisories.sh $(find . -path '*/target/bom.json' -not -path './project/*' | sed 's/^/-L /')
  ```
  Each exemption is one advisory id in `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-22wj-vf5f-wrvj"
  effectiveUntil = 2027-03-01
  reason = "h2 2.1.214 is only the in-process test database; upgrading needs the test data checked. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id; after `effectiveUntil` it fails again. OSV-Scanner only warns ("has unused
  ignores", exit 0) when an ignore no longer matches, for example after the upgrade; the template makes that fail too,
  so the list only shrinks. Never ignore by package, add an ignore without an advisory id and a reason, or run the scan
  with `|| true`.
- **A compiler warning under `-Werror`**: `@nowarn("cat=deprecation")` (the one category, or `msg=<part of the
  message>`) on the narrowest place: the expression (`Old.run(): @nowarn("cat=deprecation")`) or the definition, with a
  comment saying why. `-Wunused:nowarn` (in `-Wunused:all` and 2.13's `-Wunused`) fails the build with "@nowarn
  annotation does not suppress any warnings" once it is no longer needed, so the list only shrinks. Never drop `-Werror`,
  add `-nowarn`, or a `-Wconf:cat=<category>:s` (or `:w`, `:i`) for a whole category.
- **A WartRemover wart**: Scala 3, `@nowarn("msg=wartremover:Null")` on that one definition with the reason; stale, it
  fails like any `@nowarn`. Scala 2.13, `@SuppressWarnings(Array("org.wartremover.warts.Null"))` on that definition. WartRemover
  never reports a stale `@SuppressWarnings`, so the template `scala/wart-suppressions/WartSuppressionsAreListedTest.scala`
  (munit; copy it into the test project, set the package line) holds them to a list: `wart-suppressions.txt` at the root
  (template next to it), one line per suppression, `<path>: <Wart>  # ADR-nnnn why`:
  ```
  src/main/scala/com/acme/interop/JdbcRows.scala: Null  # ADR-0007 the JDBC driver returns null for SQL NULL
  ```
  It fails on a suppression the list does not hold, on a line no suppression matches any more (stale: delete it, so the
  list only shrinks), and on a line without an ADR. The root is `WART_REPOSITORY_ROOT` or the nearest `.git`. Never remove
  the wart from the list of warts or move it from errors to nothing.
- **An architecture rule**: today's breaches go into the frozen store (below). Never `freeze.refreeze=true` or
  `freeze.store.default.allowStoreUpdate=true` in the committed `archunit.properties`.
- **A failing test**: munit `test("name".ignore) { ... }` on that one test, with the reason and the question for the person
  in a comment; the run reports it as ignored. ScalaTest: `ignore("name") { ... }` in place of `test`. Never
  override `Test / test` to do nothing, add a `Tests.Filter` or `Tests.Exclude` to `testOptions`, pass `--exclude-tags`
  in CI, or run `testOnly` naming only the passing suites.

## The architecture rule

ArchUnit does all of it on the compiled classes: each rule names its ADR in `because(...)`, today's breaches are frozen in
a text store one line per breach, a new breach fails the test with the ADR in the message, and with
`freeze.store.default.allowStoreUpdate=false` a frozen breach that no longer occurs fails too, so the list only shrinks.
The template `scala/architecture/ArchitectureRulesTest.scala` (munit) adds the messages and the two checks ArchUnit
lacks: a rule without an ADR fails, and a store left from a removed or reworded rule fails.

1. A test project that has every module on its classpath: an application module that depends on all the others, or a new
   subproject:
   ```scala
   lazy val architecture = project
     .in(file("modules/architecture"))
     .dependsOn(core, api /* every module of the system */)
     .settings(
       publish / skip := true,
       libraryDependencies ++= Seq(
         "org.scalameta" %% "munit" % "1.3.6" % Test,
         "com.tngtech.archunit" % "archunit" % "1.5.1" % Test
       ),
       Test / fork := true, // the store path is then relative to this project's folder
       Test / javaOptions ++= sys.props.toList.collect { case (k, v) if k.startsWith("archunit.") => s"-D$k=$v" }
     )
   ```
   Add it to the root's `aggregate` so `sbt test` runs it. munit runs beside ScalaTest or any other framework the build
   already has.
2. Copy `scala/architecture/ArchitectureRulesTest.scala` into its `src/test/scala` (set the package line and
   `RootPackage`, the system's own top package) and `scala/architecture/archunit.properties` into its `src/test/resources`.
   It imports the classes under `RootPackage` from class folders only: sbt keeps each module's classes in a folder, and a
   dependency jar that shares the package prefix (a library of the same organisation) is not the system's code. With
   `exportJars := true`, drop `!location.isJar` from `SystemCode`.
3. Write the rules in `Rules`, one per decision, each ending in `.because("ADR-nnnn why")`:
   ```scala
   noClasses().that().resideInAPackage("..domain..")
     .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
     .because("ADR-0002 the domain depends on nothing outward"),
   ```
   A rule whose `that()` matches no class fails (ArchUnit's `archRule.failOnEmptyShould`): fix the package pattern, never
   switch that off. A rule is about packages, not modules: a package is often split across modules (a class of
   `acme.ast` kept in the `core` module), and the rule covers every class of that package wherever it is compiled, which
   the module layout alone does not.
4. Freeze today's breaches once (both flags: ArchUnit writes a new store as an update), read the new lines, commit the
   store folder `architecture-exceptions/` (in the test project's folder):
   ```
   sbt -Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true \
     'architecture/testOnly *ArchitectureRulesTest'
   ```
   The store is `stored.rules` (rule text to file name) and one file per rule, one line per breach
   (`Method <shop.web.Report$.title(java.sql.Connection)> calls method <java.sql.Connection.getCatalog()> in (Report.scala:3)`;
   line numbers and closure numbers are ignored when matching, so a new closure before a frozen one does not break it).
   Scala adds lines a Java reader does not expect: a method of an `object` is listed on the module class `Report$` and
   again on its static forwarder `Report`, a closure's body as `Report$.$anonfun$title$1` (2.13) or
   `Report$.title$$anonfun$1` (3), a top-level definition in Scala 3 on `<file>$package`. They are one breach in the
   source: fix the source and all of its lines go. The store is per compiled form: a module cross-built for 2.13 and 3
   freezes on the version CI tests the rules with.
5. Run the tests again: green. Prove it bites: add a class that breaks a rule (fails naming the ADR), delete it; fix one
   frozen breach without touching the store (fails: "a frozen breach no longer occurs", listing the lines), put it back.
   When a breach is really fixed, delete its lines from the store file (or run once with only
   `-Darchunit.freeze.store.default.allowStoreUpdate=true`, which removes solved lines and adds none) and commit.
6. A new rule later: add it, run the freeze command of step 4 once. Rewording a rule's text is a new rule: delete the old
   entry from `stored.rules` and its file (the test names it).
7. Record in the ADR, under "## Enforced by":
   ```
   - `architecture-test`: `modules/architecture/src/test/scala/<package path>/ArchitectureRulesTest.scala#Rules` ADR-nnnn; exceptions: <count>
   ```

## The ADR meta-check

`scala/AdrsAreEnforced/AdrsAreEnforcedTest.scala` (munit) goes into the existing test project, the architecture project
above where there is one (set the package line and `AdrFolder` at its top). The root is `ADR_REPOSITORY_ROOT` or the
nearest folder above the working directory with a `.git`. It reads each ADR's status in any common form
(`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`, a `## Status` heading with the value on the next
line, a `| **Status** | Accepted |` row, `status:` in front matter) and fails an ADR whose status cannot be read. For each
accepted ADR it takes the lines under "## Enforced by", or for an adopted ADR kept in its own format, under
`## <file name>` in `docs/adr/enforced-by.md`, and fails when there is no line, a line has a kind outside `compile`,
`analyzer`, `architecture-test`, `behaviour-test`, `review-only`, a line names a file that does not exist (`path:line` and
`path#Name` are read as `path`), or a `review-only` line gives no reason. The message names the ADR file. Proposed and
superseded ADRs are not checked; `README.md`, `template*` and the register are not ADRs. Prove it bites: point one accepted
ADR's only line at a file that does not exist, run `sbt 'architecture/testOnly *AdrsAreEnforcedTest'` (fails naming the
ADR), put it back (green).

## Tests

Use what the repository already has when it works (ScalaTest, specs2, weaver, zio-test). Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | munit 1.x (`"org.scalameta" %% "munit" % "1.3.6" % Test`) | One style: `test("name") { ... }` in a class, plain Scala, no DSL to choose between (ScalaTest has eight). Same code on Scala 2.13, 3, Scala.js and Native; one test runs from the command line; maintained by Scalameta. Apache 2.0 |
| Assertions | munit's own: `assertEquals`, `assertNoDiff`, `intercept[E]`, `clue(...)` | Failure shows the source line and a coloured diff of expected and actual. `assertEquals` is type-checked, so comparing an `Int` with a `String` does not compile |
| Effect systems | munit-cats-effect where the code uses cats-effect `IO`; weaver (Apache 2.0) only where the repository uses it; zio-test where it uses ZIO | Returns the effect from the test instead of running it by hand. All Apache 2.0 |
| Test doubles | Hand-written fakes (a trait and a small class); ScalaMock 7 where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). A fake is plain code a model reads at a glance. ScalaMock: MIT |
| HTTP seam | The framework's in-process seam: http4s `routes.orNotFound.run(Request[IO](...))`, Pekko HTTP `pekko-http-testkit` (route tests), Play `play.api.test`, Tapir's stub interpreter; for HTTP the code calls out to, sttp's backend stub or WireMock 3 (Apache 2.0) | The real routing and decoding without a port. Licence trap: Akka from 2.7 and Akka HTTP from 10.4 are under the Business Source Licence (each version turns Apache 2.0 three years after its release): a current version needs a paid licence for commercial use above the revenue threshold. Use Pekko (Apache 2.0) |
| Database seam | testcontainers-scala (`"com.dimafeng" %% "testcontainers-scala-munit"` and `-postgresql`, 0.44.x, on Testcontainers 2) with the real database engine | H2 or another in-memory stand-in passes queries the real database rejects. MIT. Needs a Docker-compatible runtime; Testcontainers Cloud is a paid extra, the library is free |
| Browser | Playwright for Java (`"com.microsoft.playwright" % "playwright"`) called from munit, or the front end's own Playwright in TypeScript when the UI is a separate front end | One browser tool for every language in the repository; auto-waiting, clear errors. Apache 2.0 |

Avoid: ScalaTest's many styles mixed in one repository (keep the one it uses), specs2 for new code (fine where it is,
less common in examples models learn from), an Oracle JDK build without checking its licence terms (use an OpenJDK build
such as Eclipse Temurin).

Red-green, one test (see it fail on an assertion, not a compile error, before writing the code):
```
sbt 'orders/testOnly com.acme.orders.OrderCancellationSuite -- *refunds*'   # munit: a glob over "Suite.test name"
sbt 'orders/testOnly com.acme.orders.OrderCancellationSpec -- -z "refunds in full"'   # ScalaTest: a substring of the name
```

## Specification by example

Plain munit, no Gherkin runner, unless people who do not read Scala write the scenarios (then Cucumber-JVM's
`cucumber-scala`, MIT). The layout is the standard ADR "how tests are organised"; in Scala:

| Spec | munit |
|---|---|
| Feature | a package directly below the specs root package in the one specs project (`...specs.ordercancellation` for `docs/specs/order-cancellation.md`) |
| Rule | an optional sub-package |
| Background (the shared Given) | the suite class: its fields set up the Given (munit makes one instance per suite: keep the Given immutable, or build it in a `FunFixture` per test) |
| Scenario | a `test("...")` |
| Scenario outline | one test whose body checks every row: `List(1 -> "one", 2 -> "two").foreach { case (n, w) => assertEquals(words(n), w, clue(n)) }`. Not a generated test per row: each would carry the same id, and the check allows one scenario per example |
| Example id | a munit tag: `test("when cancelled it is refunded in full".tag(Example("ORD-1"))) { ... }` |

The example id is a tag of our own (`scala/specs/Example.scala`, a subclass of `munit.Tag`), not a prefix in the test name
(free text, lost on a rename). As a tag, one example runs by its id: `sbt 'specs/testOnly -- --include-tags=ORD-1'`.
The specs check reads it by creating each suite of the specs project and reading its tests, without running them.

The specs project depends only on the public entry of the system (its API or application module), never its internals or
the database: a missing `dependsOn` makes a breach a compile error, and `private[pkg]` code in that entry stays out of
reach.

Setting it up:
1. A subproject `specs` with munit in test scope and one `dependsOn` on the public entry, `Test / fork := true`, in the
   root's `aggregate`.
2. `scala/specs/Example.scala` into its `src/test/scala`, in the specs root package (for example `com.acme.shop.specs`);
   every feature is a package directly below it. The package `ordercancellation` (or `order_cancellation`) belongs to
   `order-cancellation.md`.
3. `scala/specs/SpecsMatchTheirExamplesTest.scala` next to it (same package; set `SpecFolder`; the root is
   `SPEC_REPOSITORY_ROOT` or the nearest `.git` above the working directory). It fails when an example of an `Agreed`
   spec has no scenario, a scenario's id is in no spec, two scenarios prove one example, a scenario sits in another
   feature's package, a spec with open questions is `Agreed` or already has scenarios, and it holds the layout: a test in
   the specs project without an `Example` tag fails ("is a scenario without an example id"), and a scenario in the root
   package fails ("sits outside a feature package"). Only the suite `SpecsMatchTheirExamplesTest` is exempt. Suites must
   be munit suites with a no-argument constructor.
4. Prove each bites: a scenario without a tag; one in the specs root package; an example added to an agreed spec with no
   scenario (each fails naming it); then remove each and run green.
