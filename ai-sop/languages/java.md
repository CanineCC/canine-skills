# Java (JVM: Maven or Gradle)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation, build
or test fails naming the decision, remove it, green). Errors here assume JDK 21 to run the build; the code may target 17.

### 1. The compiler itself
- **Layers as build modules.** A layer that must not know another is its own Maven module or Gradle subproject without a
  dependency on it: a breach does not compile. In Gradle, depend with `implementation` (not `api`) so a module's own
  dependencies do not reach the modules above it. In Maven every `compile` dependency is transitive, so a module also sees
  what its dependencies see: keep the architecture test (rung 3) for those boundaries. Lock module dependencies with
  `lock-boundaries`.
- **Java modules (JPMS).** Where the code already has `module-info.java`, export only the public entry
  (`exports com.acme.orders.api;`); a package that is not exported cannot be used from another module. Do not introduce JPMS
  into an application only for this: build modules plus package-private visibility do the same with less friction.
- **Visibility.** Package-private (no modifier) for everything outside a package's public entry; `final` classes by default;
  `sealed` interfaces where the set of implementations is a design point.
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `double`) becomes a type:
  `public record MemberId(String value) {}`, a `Money` record. A wrong value then does not compile.
- **Warnings as errors.** `-Xlint:all -Werror` on `javac`:
  ```xml
  <!-- Maven, maven-compiler-plugin <configuration> -->
  <compilerArgs><arg>-Xlint:all</arg><arg>-Werror</arg></compilerArgs>
  ```
  ```kotlin
  // Gradle (build.gradle.kts)
  tasks.withType<JavaCompile>().configureEach { options.compilerArgs.addAll(listOf("-Xlint:all", "-Werror")) }
  ```
- **Nullability.** NullAway (MIT) with JSpecify annotations (Apache 2.0) makes a missed null check a compile error. Mark a
  package as checked with `@NullMarked` in its `package-info.java` and set `NullAway:OnlyNullMarked=true`: on an existing
  codebase, mark package by package and record the packages not yet marked as the ADR's exceptions. NullAway runs inside
  Error Prone (rung 2, wiring there).

### 2. A compiler plugin or bytecode check set to error
- **Banned APIs** ("never `LocalDateTime.now()`, use the clock", "never `Thread.sleep` in production code"): forbiddenapis
  (`de.thetaphi:forbiddenapis`, Apache 2.0). A `forbidden-signatures.txt` at the root (template:
  `java/forbidden-signatures.txt`), one signature per line and the ADR in the message:
  ```
  @defaultMessage ADR-0003 time comes from the injected java.time.Clock, never the system clock
  java.time.LocalDateTime#now()
  java.time.Instant#now()
  ```
  A breach fails the build with `Forbidden method invocation: java.time.Instant#now() [ADR-0003 ...]`.
  ```xml
  <!-- Maven: build/plugins -->
  <plugin>
    <groupId>de.thetaphi</groupId><artifactId>forbiddenapis</artifactId><version>3.11</version>
    <configuration>
      <failOnUnsupportedJava>false</failOnUnsupportedJava>
      <signaturesFiles><signaturesFile>${maven.multiModuleProjectDirectory}/forbidden-signatures.txt</signaturesFile></signaturesFiles>
      <suppressAnnotations><annotation>**.SuppressForbidden</annotation></suppressAnnotations>
    </configuration>
    <executions><execution><goals><goal>check</goal></goals></execution></executions>
  </plugin>
  ```
  ```kotlin
  // Gradle: plugins { id("de.thetaphi.forbiddenapis") version "3.11" }; runs in `check`
  forbiddenApis {
      signaturesFiles = files(rootProject.file("forbidden-signatures.txt"))
      suppressAnnotations = setOf("**.SuppressForbidden")
  }
  tasks.named("forbiddenApisTest") { enabled = false } // only when tests may use the banned API
  ```
  `${maven.multiModuleProjectDirectory}` is the folder that holds `.mvn/`: create `.mvn/` at the root if it is missing.
- **Bug patterns and null checks**: Error Prone (Apache 2.0) with NullAway, errors fail the build. Maven needs
  `.mvn/jvm.config` at the root with the `--add-exports`/`--add-opens` lines for `jdk.compiler` from the Error Prone
  installation page, then in the compiler plugin:
  ```xml
  <compilerArgs>
    <arg>-Xlint:all</arg><arg>-Werror</arg>
    <arg>-XDcompilePolicy=simple</arg>
    <arg>-XDaddTypeAnnotationsToSymbol=true</arg>
    <arg>--should-stop=ifError=FLOW</arg>
    <arg>-Xplugin:ErrorProne -XepDisableWarningsInGeneratedCode -Xep:NullAway:ERROR -XepOpt:NullAway:OnlyNullMarked=true</arg>
  </compilerArgs>
  <annotationProcessorPaths>
    <path><groupId>com.google.errorprone</groupId><artifactId>error_prone_core</artifactId><version>2.53.0</version></path>
    <path><groupId>com.uber.nullaway</groupId><artifactId>nullaway</artifactId><version>0.14.4</version></path>
  </annotationProcessorPaths>
  ```
  On JDK 21 Error Prone refuses to run without `-XDaddTypeAnnotationsToSymbol=true`. Gradle:
  ```kotlin
  // plugins { id("net.ltgt.errorprone") version "5.2.0" }
  dependencies {
      errorprone("com.google.errorprone:error_prone_core:2.53.0")
      errorprone("com.uber.nullaway:nullaway:0.14.4")
      implementation("org.jspecify:jspecify:1.0.0")
  }
  tasks.withType<JavaCompile>().configureEach {
      options.errorprone {
          disableWarningsInGeneratedCode = true
          check("NullAway", net.ltgt.gradle.errorprone.CheckSeverity.ERROR)
          option("NullAway:OnlyNullMarked", "true")
      }
  }
  ```
  Raise a single Error Prone check the ADR needs to an error with `-Xep:<CheckName>:ERROR` (Gradle:
  `check("<CheckName>", CheckSeverity.ERROR)`).
- **"This part must not use that"** by package or class name: ArchUnit (rung 3). In Java it runs as a test, not in the
  compiler; see "The architecture rule".

### 3. An architecture test
ArchUnit (Apache 2.0) in the test project that has every module on its classpath: dependency rules between packages, layers
(`layeredArchitecture()`, `onionArchitecture()`), naming ("every class implementing `Handler` lives in `..handlers..`"),
annotations ("every `@RestController` method declares `@PreAuthorize`"). Template and setup in "The architecture rule".

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a JUnit test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class:
- **A vulnerable dependency with no fixed release**: OSV-Scanner (Apache 2.0, no API key; install the release binary for
  the platform from the project's GitHub releases and check it against the published SHA256SUMS) with the template
  `java/check-advisories.sh` at the root. Each exemption is one advisory id in `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-22wj-vf5f-wrvj"
  effectiveUntil = 2027-03-01
  reason = "h2 2.1.214 is only the in-process test database; upgrading needs the test data checked. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id. After `effectiveUntil` the advisory fails again. OSV-Scanner only warns
  ("has unused ignores", exit 0) when an ignore no longer matches, for example after the upgrade; the template makes that
  fail too, so the list only shrinks. Run it on what the build really resolves:
  ```
  # Maven: let Maven resolve the whole reactor into a CycloneDX SBOM, then scan it
  mvn org.cyclonedx:cyclonedx-maven-plugin:2.9.3:makeAggregateBom -DoutputFormat=json
  sh check-advisories.sh -L target/bom.json
  # Gradle: turn on dependency locking once (dependencyLocking { lockAllConfigurations() } in build.gradle.kts,
  # then ./gradlew dependencies --write-locks, commit gradle.lockfile), then
  sh check-advisories.sh -L gradle.lockfile
  ```
  Do not point it at `pom.xml` in a multi-module build: OSV-Scanner resolves a pom against Maven Central only, cannot find
  the sibling modules and fails for that reason, not for an advisory. Never ignore by package, add an ignore without an
  advisory id and a reason, or run the scan with `|| true`.
  Alternative where a team already has it: OWASP dependency-check (Apache 2.0; needs a free NVD API key), one `<suppress>`
  per advisory with its `<cve>` or `<vulnerabilityName>` in the plugin's `suppressionFile`; never raise `failBuildOnCVSS` to
  11 or set `skip`. Before relying on it, prove that a suppression left behind after an upgrade fails the build; if it only
  logs, check the suppressions by hand on every upgrade.
- **A compiler warning under `-Werror`**: `@SuppressWarnings("deprecation")` (the one lint key) on the narrowest
  declaration, a local variable or the method, with a comment saying why. Never drop `-Werror` or add `-Xlint:-<key>`.
- **An Error Prone or NullAway finding**: `@SuppressWarnings("<CheckName>")` (`"NullAway"`) on that method with the reason.
  Never `-Xep:<CheckName>:OFF` or `-XepDisableAllChecks`; for NullAway, leave the package without `@NullMarked` and list it
  in the ADR's exceptions instead of switching the check off.
- **A banned API in one place**: a `@SuppressForbidden(reason = "...")` annotation of your own (any annotation with that
  simple name, `@Retention(CLASS)`) on that method. Never remove the signature, set `failOnViolation` false or skip the goal.
- **An architecture rule**: today's breaches go into the frozen store (below). Never `freeze.refreeze=true` or
  `freeze.store.default.allowStoreUpdate=true` in the committed `archunit.properties`.
- **A failing test**: `@Disabled("why; the question for the person")` on that one test. Never `-DskipTests`,
  `-Dmaven.test.failure.ignore`, `testFailureIgnore`, surefire `<excludes>`, or Gradle `ignoreFailures = true`.

## The architecture rule

ArchUnit does all of it: each rule is a line of Java naming its ADR in `because(...)`, today's breaches are frozen in a text
store one line per breach, a new breach fails the test with the ADR in the message, and with
`freeze.store.default.allowStoreUpdate=false` a frozen breach that no longer occurs fails too, so the list only shrinks.
The template `java/architecture/ArchitectureRulesTest.java` adds the messages and the two checks ArchUnit lacks: a rule
without an ADR fails, and a store left from a removed or reworded rule fails.

1. Add `com.tngtech.archunit:archunit:1.5.1` (test scope) to the test project that has every module on its classpath (an
   application module, or a new `architecture-tests` module depending on all of them).
2. Copy `java/architecture/ArchitectureRulesTest.java` into its `src/test/java` (set the package line and `ROOT_PACKAGE`,
   the system's own top package) and `java/architecture/archunit.properties` into its `src/test/resources`.
3. Write the rules in `RULES`, one per decision, each ending in `.because("ADR-nnnn why")`:
   ```java
   noClasses().that().resideInAPackage("..domain..")
           .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
           .because("ADR-0002 the domain depends on nothing outward"),
   noClasses().that().resideOutsideOfPackage("com.acme.time..")
           .should().callMethod(java.time.LocalDateTime.class, "now")
           .because("ADR-0003 time comes from the clock"),
   ```
   A rule whose `that()` matches no class fails (ArchUnit's `archRule.failOnEmptyShould`): fix the package pattern, never
   switch that off.
4. Freeze today's breaches once (both flags: ArchUnit writes a new store as an update), read the new lines, commit the
   store folder `architecture-exceptions/` (in the test project's folder):
   ```
   mvn test -pl <module> -am -Dtest=ArchitectureRulesTest -Dsurefire.failIfNoSpecifiedTests=false \
     -Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true
   ./gradlew :<module>:test --tests '*ArchitectureRulesTest' \
     -Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true
   ```
   Gradle does not hand `-D` options to the test JVM; forward ArchUnit's in the `test` task, and show failure messages:
   ```kotlin
   tasks.test {
       useJUnitPlatform()
       testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
       System.getProperties().stringPropertyNames().filter { it.startsWith("archunit.") }
           .forEach { systemProperty(it, System.getProperty(it)) }
   }
   ```
   The store is `stored.rules` (rule text to file name) and one file per rule, one line per breach
   (`Method <a.B.c()> calls method <java.time.LocalDateTime.now()> in (B.java:15)`; line numbers are ignored when matching).
   A new call in a frozen file still fails, and so does the same call in another file.
5. Run the tests again: green. Prove it bites: add a class that breaks a rule (fails naming the ADR), delete it; fix one
   frozen breach without touching the store (fails: "a frozen breach no longer occurs", listing the line), put it back.
   When a breach is really fixed, delete its line from the store file (or run once with only
   `-Darchunit.freeze.store.default.allowStoreUpdate=true`, which removes solved lines and adds none) and commit.
6. A new rule later: add it, run the freeze command of step 4 once. Rewording a rule's text is a new rule: delete the old
   entry from `stored.rules` and its file (the test names it).
7. Record in the ADR, under "## Enforced by":
   ```
   - `architecture-test`: `<module>/src/test/java/<package path>/ArchitectureRulesTest.java#RULES` ADR-nnnn; exceptions: <count>
   ```

## The ADR meta-check

`java/AdrsAreEnforced/AdrsAreEnforcedTest.java` goes into the existing test project (JUnit Jupiter; set the package line and
`ADR_FOLDER` at its top). The root is `ADR_REPOSITORY_ROOT` or the nearest folder above the working directory with a
`.git`. It reads each ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, a `## Status` heading, a
`| **Status** | Accepted |` row, `status:` in front matter) and fails an ADR whose status cannot be read. For each accepted
ADR it takes the lines under "## Enforced by", or for an adopted ADR kept in its own format, under `## <file name>` in
`docs/adr/enforced-by.md`, and fails when there is no line, a line has a kind outside `compile`, `analyzer`,
`architecture-test`, `behaviour-test`, `review-only`, a line names a file that does not exist (`path:line` and `path#Name`
are read as `path`), or a `review-only` line gives no reason. The message names the ADR file. Proposed and superseded ADRs
are not checked; `README.md`, `template*` and the register are not ADRs. Prove it bites: point one accepted ADR's only line
at a file that does not exist, run `mvn test -Dtest=AdrsAreEnforcedTest` (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | JUnit Jupiter: JUnit 6 (`org.junit:junit-bom:6.1.3`, Java 17+), or the 5.x the repository already has | Plain classes and methods, a new instance per test, one test runs from the command line, the standard every tool reads. EPL 2.0 |
| Assertions | AssertJ (`assertj-core` 3.27.x) | Fluent, typed, failure messages show expected and actual and the differing element. Apache 2.0. Stay on 3.x; 4.0 is a milestone |
| Test doubles | Hand-written fakes; Mockito 5 where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). MIT. Mockito 5 uses the inline mock maker, which attaches an agent at run time; JDK 21+ warns and a future JDK will refuse. Load it as a Java agent (below) |
| HTTP seam | The framework's in-process server: Spring Boot `@SpringBootTest(webEnvironment = RANDOM_PORT)` with MockMvc or `RestTestClient`, Quarkus `@QuarkusTest` with REST Assured; WireMock 3 for HTTP the system calls out to | Drives the real pipeline in the test JVM. Apache 2.0 |
| Database seam | Testcontainers 2.x (`org.testcontainers:testcontainers-postgresql` and the like) with the real database engine | H2 or another in-memory stand-in passes queries the real database rejects. MIT. Needs a Docker-compatible runtime; Testcontainers Cloud is a paid extra, the library is free |
| Browser | Playwright for Java (`com.microsoft.playwright:playwright`), or the front end's own Playwright in TypeScript when the UI is a separate front end | One browser tool for every language in the repository; auto-waiting, clear errors. Apache 2.0 |

Avoid: PowerMock (unmaintained, breaks on current JDKs), JUnit 4 for new tests (use Jupiter; the vintage engine runs old
ones), an Oracle JDK build without checking its licence terms for production use (use an OpenJDK build such as Eclipse
Temurin).

Mockito as a Java agent, so the JDK does not warn about it attaching itself:
```xml
<!-- Maven: maven-dependency-plugin goal `properties` (sets ${org.mockito:mockito-core:jar}), then surefire -->
<properties><argLine></argLine></properties>
<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.9.0</version>
  <executions><execution><goals><goal>properties</goal></goals></execution></executions></plugin>
<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.5.4</version>
  <configuration><argLine>@{argLine} -javaagent:${org.mockito:mockito-core:jar}</argLine></configuration></plugin>
```
```kotlin
// Gradle
val mockitoAgent = configurations.create("mockitoAgent")
dependencies { mockitoAgent("org.mockito:mockito-core:5.25.0") { isTransitive = false } }
tasks.test { jvmArgs("-javaagent:${mockitoAgent.asPath}") }
```
`@{argLine}` keeps what JaCoCo or another plugin adds; the empty `argLine` property lets it resolve when nothing does.

Red-green, one test (see it fail on an assertion, not a compile error, before writing the code):
```
mvn test -Dtest='OrderCancellationTest#refunds_in_full'                      # one module
mvn test -pl orders -am -Dtest='OrderCancellationTest#refunds_in_full' -Dsurefire.failIfNoSpecifiedTests=false
./gradlew :orders:test --tests 'com.acme.orders.OrderCancellationTest.refunds_in_full'
```

## Specification by example

Plain JUnit Jupiter, no Gherkin runner, unless people who do not read Java write the scenarios (then Cucumber-JVM, MIT).
The layout is the standard ADR "how tests are organised"; in Java:

| Spec | JUnit Jupiter |
|---|---|
| Feature | a package directly below the specs root package in the one specs module (`...specs.ordercancellation` for `docs/specs/order-cancellation.md`) |
| Rule | an optional sub-package |
| Background (the shared Given) | the scenario class; its `@BeforeEach` sets up the Given (JUnit makes a new instance per test) |
| Scenario | a method, `@Test` |
| Scenario outline | `@ParameterizedTest` with `@CsvSource` or `@MethodSource` |
| Example id | `@Example("ORD-1")` on the method |

The example id is an annotation of our own (`java/specs/Example.java`, runtime retention), not a display-name prefix (free
text, lost on a rename) and not `@Tag` (tags are for selecting runs; add `@Tag("ORD-1")` too only if the team wants to run
one example by id). The specs check reads it by reflection over the compiled classes of the specs module.

The specs module depends only on the public entry of the system (its API or application module), never its internals or the
database: a missing dependency makes a breach a compile error, and package-private classes in that entry stay out of reach.

Setting it up:
1. A module `specs` (Maven `<module>specs</module>` with an artifactId ending in `-specs`, or a Gradle subproject), JUnit
   Jupiter in test scope, one dependency on the public entry (Gradle: `testImplementation(project(":api"))`).
2. `java/specs/Example.java` into its `src/test/java`, in the specs root package (for example `com.acme.shop.specs`); every
   feature is a package directly below it. The package `ordercancellation` (or `order_cancellation`) belongs to
   `order-cancellation.md`.
3. `java/specs/SpecsMatchTheirExamplesTest.java` next to it (same package; set `SPEC_FOLDER`; the root is
   `SPEC_REPOSITORY_ROOT` or the nearest `.git` above the working directory). It fails when an example of an `Agreed` spec
   has no scenario, a scenario's id is in no spec, two scenarios prove one example, a scenario sits in another feature's
   package, a spec with open questions is `Agreed` or already has scenarios, and it holds the layout: a `@Test`,
   `@ParameterizedTest`, `@RepeatedTest`, `@TestFactory` or `@TestTemplate` method without `@Example` fails ("is a scenario
   without an example id"), and a scenario in the root package fails ("sits outside a feature package"). Only the class
   `SpecsMatchTheirExamplesTest` is exempt.
4. Prove each bites: a scenario without `@Example`; one in the specs root package; an example added to an agreed spec with no
   scenario (each fails naming it); then remove each and run green.
