# Kotlin (JVM: Gradle)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation, build
or test fails naming the decision, remove it, green). Written for Kotlin 2.x on the JVM with Gradle (Kotlin DSL shown); the
last paragraph of each part says what differs for Android and Kotlin Multiplatform (KMP).

### 1. The compiler itself
- **Layers as Gradle modules.** A layer that must not know another is its own subproject without a dependency on it: a
  breach does not compile. Depend with `implementation`, not `api`, so a module's own dependencies do not leak upward.
  Lock module dependencies with `lock-boundaries`.
- **`internal` visibility.** `internal` is visible only inside its Gradle module (more exactly, its compilation): everything
  outside a module's public entry is `internal`, and another module cannot use it. In a library module turn on
  `kotlin { explicitApi() }`: a declaration without a visibility modifier is then a compile error, so nothing becomes
  public by accident. Classes are final by default; keep them so unless inheritance is a design point, and use `sealed`
  interfaces where the set of implementations is one (a `when` over them must then be exhaustive).
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `Double`) becomes a type that
  costs nothing at run time: `@JvmInline value class MemberId(val value: String)`. A wrong value then does not compile.
- **Opt-in markers.** An API that only some code may use ("raw SQL only inside a repository") gets an opt-in marker at
  ERROR level. A use without `@OptIn` is a compile error that prints the ADR:
  ```kotlin
  @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "ADR-0004 raw SQL only inside a repository")
  @Retention(AnnotationRetention.BINARY)
  annotation class RawSql

  @RawSql fun execute(sql: String): Int = ...
  ```
  Each allowed place carries `@OptIn(RawSql::class)` on the narrowest declaration: the exceptions are the `@OptIn` sites,
  one per breach. Never add `optIn.add("...RawSql")` to the compiler options: that opts the whole module in.
- **Null safety.** Kotlin's types already separate `String` from `String?`. For Java libraries, read their nullability
  annotations strictly: `freeCompilerArgs.add("-Xjsr305=strict")`.
- **Warnings as errors.**
  ```kotlin
  // build.gradle.kts of every module (or a convention plugin)
  kotlin { compilerOptions { allWarningsAsErrors = true } }
  ```
- **Android and KMP.** Same options; in KMP set them for every target in `kotlin { compilerOptions { ... } }`. In KMP,
  `internal` and `expect`/`actual` work per module across targets.

### 2. A linter rule set to error
- **Banned APIs and imports** ("never `LocalDateTime.now()`, use the clock", "no `java.sql` outside infrastructure"):
  detekt 1.23.8 (Apache 2.0), `ForbiddenMethodCall` and `ForbiddenImport` with the ADR in each reason. Template:
  `kotlin/detekt.yml` at the root:
  ```yaml
  style:
    ForbiddenMethodCall:
      active: true
      methods:
        - value: 'java.time.LocalDateTime.now'
          reason: 'ADR-0003 time comes from the injected java.time.Clock, never the system clock'
  ```
  A breach fails with `The method java.time.LocalDateTime.now has been forbidden: ADR-0003 time comes from ...
  [ForbiddenMethodCall]`.
  ```kotlin
  // build.gradle.kts: plugins { id("io.gitlab.arturbosch.detekt") version "1.23.8" }
  detekt {
      buildUponDefaultConfig = true
      config.setFrom(rootProject.files("detekt.yml"))
  }
  tasks.named("check") { dependsOn("detektMain", "detektTest") }
  ```
  `ForbiddenMethodCall` needs type resolution: it reports only in `detektMain` and `detektTest`. The plain `detekt` task,
  the one `check` runs, passes over a forbidden call without a word. Wire the two tasks into `check` as above. In a KMP or
  Android module the type-resolving tasks are per target or variant: list them with
  `./gradlew :<module>:tasks --all | grep detekt` and wire the JVM or debug one.
  detekt 2.0 (plugin id `dev.detekt`) is still an alpha in December 2026: stay on 1.23.8. If the build forces one Kotlin
  version on every configuration and detekt then reports that it was compiled with another, leave the `detekt`
  configuration out of that rule.
- **Formatting** is not an architecture rule: ktlint (MIT) or detekt's formatting plugin, if the repository wants one.
- **"This part must not use that"** by package: ArchUnit (rung 3). It runs as a test over the compiled classes.

### 3. An architecture test
ArchUnit (Apache 2.0) reads the bytecode Kotlin produces: dependency rules between packages, layers
(`layeredArchitecture()`, `onionArchitecture()`), naming, annotations. Template and setup in "The architecture rule".
What the bytecode shows of Kotlin: a top-level function in `Report.kt` lives in the class `ReportKt`; `internal` is public in
bytecode; a `const val` is copied into its users (no dependency is left to see), and so is the body of an `inline` function
(its calls appear in each caller). Write rules about packages, not about top-level functions or constants.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it, named
after the decision.

## A build red before the setup

Exempt the named item, never the class:
- **A vulnerable dependency with no fixed release**: OSV-Scanner (Apache 2.0, no API key; install the release binary for
  the platform from the project's GitHub releases and check it against the published SHA256SUMS) over Gradle's lockfiles,
  with the template `kotlin/check-advisories.sh` at the root. Turn on locking in every module and write the locks:
  ```kotlin
  dependencyLocking { lockAllConfigurations() }   // build.gradle.kts of every module, or allprojects { }
  ```
  ```
  ./gradlew dependencies --write-locks                 # the root project
  ./gradlew :orders:dependencies --write-locks         # and each module
  sh check-advisories.sh -L gradle.lockfile -L orders/gradle.lockfile
  ```
  Commit the `gradle.lockfile` files; after adding a dependency, write the locks again (the build refuses a dependency not
  in the lock). Each exemption is one advisory id in `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-599f-7c49-w659"
  effectiveUntil = 2027-03-01
  reason = "commons-text 1.9: no untrusted input reaches StringSubstitutor. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id; after `effectiveUntil` it fails again. OSV-Scanner only warns ("has unused
  ignores", exit 0) when an ignore no longer matches, for example after the upgrade; the template makes that fail, so the
  list only shrinks. When osv.dev cannot be reached the scan fails; never ignore by package, without an id and a reason,
  or run the scan with `|| true`.
- **A compiler warning under `allWarningsAsErrors`**: `@Suppress("DEPRECATION")` (the one warning's name) on the narrowest
  declaration, with a comment saying why. Never set `allWarningsAsErrors = false`, `suppressWarnings = true`, `-nowarn`,
  or `-Xwarning-level=<NAME>:disabled` (or `:warning`, which also lets it past) for the whole module.
- **A detekt finding**: `@Suppress("ForbiddenMethodCall")` (the rule id) on that function or class, with the reason. Never
  `ignoreFailures = true`, `maxIssues` above 0, `active: false` on the rule, or a detekt baseline file: a baseline entry
  that no longer matches anything passes without a word, so it never shrinks. Where today's breaches of a rule are many,
  express the rule in ArchUnit instead (`callMethod`, `dependOnClassesThat`) and freeze them there.
- **An opt-in marker**: `@OptIn(<Marker>::class)` on the one declaration, never the module-wide `optIn` compiler option.
- **An architecture rule**: today's breaches go into the frozen store (below). Never `freeze.refreeze=true` or
  `freeze.store.default.allowStoreUpdate=true` in the committed `archunit.properties`.
- **A failing test**: `@Disabled("why; the question for the person")` (`org.junit.jupiter.api.Disabled`) on that one test.
  `kotlin.test.Ignore` also skips it but carries no reason: prefer `@Disabled`. Never `-x test`, `ignoreFailures = true`
  or `filter { excludeTestsMatching(...) }`.

## The architecture rule

ArchUnit does all of it on Kotlin bytecode: each rule is a line of Kotlin naming its ADR in `because(...)`, today's breaches
are frozen in a text store one line per breach, a new breach fails the test with the ADR in the message, and with
`freeze.store.default.allowStoreUpdate=false` a frozen breach that no longer occurs fails too, so the list only shrinks.
The template `kotlin/architecture/ArchitectureRulesTest.kt` adds the messages and the two checks ArchUnit lacks: a rule
without an ADR fails, and a store left from a removed or reworded rule fails.

1. In the module whose tests have every module on their classpath (the application module, or a new
   `architecture-tests` module depending on all of them), add JUnit Jupiter and
   `testImplementation("com.tngtech.archunit:archunit:1.5.1")`.
2. Copy `kotlin/architecture/ArchitectureRulesTest.kt` into its `src/test/kotlin` (set the package line and
   `ROOT_PACKAGE`, the system's own top package) and `kotlin/architecture/archunit.properties` into `src/test/resources`.
3. Write the rules in `RULES`, one per decision, each ending in `.because("ADR-nnnn why")`:
   ```kotlin
   noClasses().that().resideInAPackage("..domain..")
       .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
       .because("ADR-0002 the domain depends on nothing outward"),
   noClasses().that().resideOutsideOfPackage("com.acme.time..")
       .should().callMethod(java.time.LocalDateTime::class.java, "now")
       .because("ADR-0003 time comes from the clock"),
   ```
   A rule whose `that()` matches no class fails (ArchUnit's `archRule.failOnEmptyShould`): fix the package pattern, never
   switch that off.
4. Let Gradle hand ArchUnit's `-D` options to the test JVM, show failure messages, and make the store and the docs inputs
   of the test task (without that, editing them leaves the task UP-TO-DATE and a red stays hidden):
   ```kotlin
   tasks.test {
       useJUnitPlatform()
       testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
       System.getProperties().stringPropertyNames().filter { it.startsWith("archunit.") }
           .forEach { systemProperty(it, System.getProperty(it)) }
       inputs.files(fileTree("architecture-exceptions")).withPropertyName("architectureExceptions")
       inputs.files(fileTree(rootProject.file("docs"))).withPropertyName("docs")
   }
   ```
5. Freeze today's breaches once (both flags: ArchUnit writes a new store as an update), read the new lines, commit the
   store folder `architecture-exceptions/` (in the module's folder):
   ```
   ./gradlew :<module>:test --tests '*ArchitectureRulesTest' \
     -Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true
   ```
   The store is `stored.rules` (rule text to file name) and one file per rule, one line per breach
   (`Method <shop.web.ReportKt.title(java.sql.Connection)> calls method <java.sql.Connection.getCatalog()> in (Report.kt:2)`;
   line numbers are ignored when matching). A new use in a frozen file still fails, and so does the same use in another file.
6. Run the tests again: green. Prove it bites: add a class that breaks a rule (fails naming the ADR), delete it; fix one
   frozen breach, or add a line to the store that matches no breach (fails: "a frozen breach no longer occurs", listing the
   line), undo it. When a breach is really fixed, delete its line from the store file (or run once with only
   `-Darchunit.freeze.store.default.allowStoreUpdate=true`, which removes solved lines and adds none) and commit.
7. A new rule later: add it, run the freeze command once. Rewording a rule's text is a new rule: delete the old entry from
   `stored.rules` and its file (the test names it).
8. Record in the ADR, under "## Enforced by":
   ```
   - `architecture-test`: `<module>/src/test/kotlin/<package path>/ArchitectureRulesTest.kt#RULES` ADR-nnnn; exceptions: <count>
   ```

KMP: put the test and `archunit.properties` in `src/jvmTest` of a module with a JVM target and run `:<module>:jvmTest`;
the rules see common code as the JVM target compiles it. The template already leaves out test classes at
`build/classes/kotlin/jvm/test` (ArchUnit's own filter misses that path; without it, test code lands in the store). A
module without a JVM target cannot be checked this way. Android: run it as a local unit test
(`./gradlew :app:testDebugUnitTest`) and read the first frozen store: if it holds test classes, add their class folder to
`NOT_TESTS`.

## The ADR meta-check

`kotlin/AdrsAreEnforced/AdrsAreEnforcedTest.kt` goes into an existing JVM test source set (JUnit Jupiter; set the package
line and `ADR_FOLDER` at its top). The root is `ADR_REPOSITORY_ROOT` or the nearest folder above the working directory with
a `.git`. It reads each ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`,
a `## Status` heading with the value on the next line, a `| **Status** | Accepted |` row, `status:` in front matter) and
fails an ADR whose status cannot be read. For each accepted ADR it takes the lines under "## Enforced by", or for an adopted
ADR kept in its own format, under `## <file name>` in `docs/adr/enforced-by.md`, and fails when there is no line, a line
has a kind outside `compile`, `analyzer`, `architecture-test`, `behaviour-test`, `review-only`, a line names a file that does
not exist (`path:line` and `path#Name` are read as `path`), or a `review-only` line gives no reason. The message names the
ADR file. Proposed and superseded ADRs are not checked; `README.md`, `template*` and the register are not ADRs. Declare the
ADR folder as an input of the test task (step 4 above), or an edited ADR leaves the task UP-TO-DATE. Prove it bites: point
one accepted ADR's only line at a file that does not exist, run `./gradlew :<module>:test --tests '*AdrsAreEnforcedTest'`
(fails naming the ADR), put it back (green). KMP: `src/jvmTest/kotlin` and `:<module>:jvmTest`.

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | JUnit Jupiter (JUnit 6, `org.junit:junit-bom:6.1.3`, or the 5.x the repository has) with `kotlin("test")` | Plain classes and functions with sentence names in backticks, one test runs from the command line, every tool reads it. EPL 2.0. Kotest's framework (Apache 2.0) is fine where it is already used, but its tests are lambdas: filters and the specs check cannot see them as functions |
| Assertions | Kotest assertions (`io.kotest:kotest-assertions-core` 6.2.x) on JUnit | `actual shouldBe expected`, typed, failure messages show the difference (`Element differ at index: [2]`). Apache 2.0. `kotlin.test` asserts for the plain cases |
| Test doubles | Hand-written fakes (an in-memory implementation of the interface); MockK 1.14.x where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). Apache 2.0. MockK attaches an agent at run time and JDK 21+ warns: add `jvmArgs("-XX:+EnableDynamicAgentLoading")` to the test task |
| HTTP seam | The framework's in-process server: Ktor `testApplication` (`io.ktor:ktor-server-test-host` 3.x), Spring Boot `@SpringBootTest` with `WebTestClient` or MockMvc; Ktor `MockEngine` or WireMock 3 for HTTP the system calls out to | Drives the real pipeline in the test JVM. Apache 2.0 |
| Database seam | Testcontainers 2.x (`org.testcontainers:testcontainers-postgresql` and the like) with the real database engine | H2 or another in-memory stand-in passes queries the real database rejects. MIT. Needs a Docker-compatible runtime; Testcontainers Cloud is a paid extra, the library is free |
| Browser | Playwright for Java (`com.microsoft.playwright:playwright`), or the front end's own Playwright in TypeScript when the UI is a separate front end | One browser tool for every language in the repository; auto-waiting, clear errors. Apache 2.0 |

Avoid: Spek (unmaintained), PowerMock, mocking your own classes, JUnit 4 for new tests, an Oracle JDK build without
checking its licence terms for production use (use an OpenJDK build such as Eclipse Temurin). Android: local unit tests
on the JVM as above; instrumented tests only for what needs a device. Backticked names with spaces are not allowed in
Android instrumented tests before API 30: use `snake_case` names there.

Red-green, one test (see it fail on an assertion, not a compile error, before writing the code):
```
./gradlew :orders:test --tests 'com.acme.orders.OrderCancellationTest.refunds in full'
./gradlew :orders:jvmTest --tests 'com.acme.orders.OrderCancellationTest.refunds in full'        # KMP
./gradlew :app:testDebugUnitTest --tests 'com.acme.orders.OrderCancellationTest.refunds in full'  # Android
```

## Specification by example

Plain JUnit Jupiter, no Gherkin runner, unless people who do not read Kotlin write the scenarios (then Cucumber-JVM, MIT).
The layout is the standard ADR "how tests are organised"; in Kotlin:

| Spec | JUnit Jupiter in Kotlin |
|---|---|
| Feature | a package directly below the specs root package in the one specs module (`...specs.ordercancellation` for `docs/specs/order-cancellation.md`) |
| Rule | an optional sub-package |
| Background (the shared Given) | the scenario class: its properties and `@BeforeEach` set up the Given (JUnit makes a new instance per test) |
| Scenario | a function with `@Test` and a sentence name in backticks |
| Scenario outline | `@ParameterizedTest` with `@CsvSource` or `@MethodSource` |
| Example id | `@Example("ORD-1")` on the function |

The example id is an annotation of our own (`kotlin/specs/Example.kt`, runtime retention), not a prefix in the backticked
name (free text, lost on a rename) and not `@Tag` (tags select runs). The specs check reads it by reflection over the
compiled classes of the specs module.

The specs module depends only on the public entry of the system (its API or application module), never its internals or the
database: a missing dependency makes a breach a compile error, and `internal` declarations of that entry stay out of reach.

Setting it up:
1. A Gradle subproject `specs` with JUnit Jupiter and `kotlin("test")` in test scope and one dependency on the public entry:
   `testImplementation(project(":api"))`.
2. `kotlin/specs/Example.kt` into its `src/test/kotlin`, in the specs root package (for example `com.acme.shop.specs`);
   every feature is a package directly below it. The package `ordercancellation` (or `order_cancellation`) belongs to
   `order-cancellation.md`.
3. `kotlin/specs/SpecsMatchTheirExamplesTest.kt` next to it (same package; set `SPEC_FOLDER`; the root is
   `SPEC_REPOSITORY_ROOT` or the nearest `.git` above the working directory), and the specs as an input of the test task:
   `tasks.test { inputs.files(fileTree(rootProject.file("docs/specs"))).withPropertyName("specs") }` (without it, an
   edited spec leaves the task UP-TO-DATE and green). It fails when an example of an `Agreed` spec has no scenario, a
   scenario's id is in no spec, two scenarios prove one example, a scenario sits in another feature's package, a spec with
   open questions is `Agreed` or already has scenarios, and it holds the layout: a `@Test`, `@ParameterizedTest`,
   `@RepeatedTest`, `@TestFactory` or `@TestTemplate` function without `@Example` fails ("is a scenario without an example
   id"), and a scenario in the root package fails ("sits outside a feature package"). Only the class
   `SpecsMatchTheirExamplesTest` is exempt.
4. Prove each bites: a scenario without `@Example`; one in the specs root package; an example added to an agreed spec with no
   scenario (each fails naming it); then remove each and run green.

KMP: the specs module has a JVM target and its scenarios are in `src/jvmTest/kotlin` (run `:specs:jvmTest`); scenarios in
`commonTest` run on every target, but the check reads only the JVM classes, so keep them in `jvmTest`. Android: put the specs
in a plain Kotlin JVM module over the domain and application modules where the code allows it; otherwise in the app's local
unit tests (`testDebugUnitTest`).
