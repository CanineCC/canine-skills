# PHP (Composer)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

Install every tool as a dev dependency with Composer (`composer require --dev ...`) and commit `composer.lock`. The templates
need PHP 8.1 and PHPUnit 10 or later (PHPUnit 12 needs PHP 8.3, PHPUnit 13 and Pest 5 PHP 8.4). Run each check from CI and from a Composer
script, so one command runs them all:
```json
"scripts": {
    "analyse": "phpstan analyse",
    "check-advisories": "@php check-advisories.php",
    "test": "phpunit",
    "check": ["@analyse", "@check-advisories", "@test"]
}
```

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the check fails naming the decision, remove it, green).

### 1. The type checker at its highest level
PHP checks types only at run time, so the first rung is PHPStan (MIT) at level `max` with phpstan-strict-rules (MIT).
PHPStan is picked over Psalm for its extensions (the architecture and banned-call rules below are PHPStan extensions) and
because a stale exemption fails by default (`reportUnmatchedIgnoredErrors` is on). Where the repository already runs
Psalm, keep one checker, not two.
```
composer require --dev phpstan/phpstan phpstan/extension-installer phpstan/phpstan-strict-rules
```
```neon
# phpstan.neon (extension-installer includes each extension's own config)
parameters:
    level: max
    paths: [src, tests]
    reportIgnoresWithoutComments: true   # an exemption needs its reason, and names its error identifier
```
- **`declare(strict_types=1)` in every file**, so a wrong scalar is a `TypeError` instead of a silent conversion. PHPStan
  does not check that it is there; PHP-CS-Fixer (MIT) does, and fails listing each file without it:
  `vendor/bin/php-cs-fixer check --rules=declare_strict_types --allow-risky=yes src tests` (or the same rule in
  `.php-cs-fixer.dist.php`).
- **The type system.** An ADR about values (an id is never a bare `string`, money is never a `float`) becomes a type:
  `final readonly class MemberId { public function __construct(public string $value) {} }`. Passing a bare string where a
  `MemberId` is wanted is then `Parameter #1 $member of method ... expects MemberId, string given`.
- **Closed sets.** An `enum` for a closed set; a `match` over it that misses a case fails PHPStan (`Match expression does
  not handle remaining value: Status::Shipped`), so a new case is an error wherever it is not handled.
- **Visibility.** PHP has no package-private: `final` classes by default, `private` members, `readonly` properties. Separate
  Composer packages do not stop a breach (every package shares one autoloader), and PHPStan checks `@internal` only across
  root namespaces, so a boundary inside the application is a rung-2 rule.
- **An existing codebase.** Turn on level `max` for the whole project and record today's errors once in a baseline:
  `vendor/bin/phpstan analyse --generate-baseline` writes `phpstan-baseline.neon` (add it under `includes:`). Each entry is
  one file, one message and a count; an entry that no longer matches fails ("was not matched in reported errors"), and so
  does a count that changed, so the baseline only shrinks. Never generate it again to absorb new errors.

### 2. A PHPStan rule (every rule fails the run)
- **Banned APIs** ("never `time()`, use the clock", "never `new \DateTimeImmutable()` outside the clock"):
  spaze/phpstan-disallowed-calls (MIT). The ADR goes in the message:
  ```neon
  parameters:
      disallowedFunctionCalls:
          -
              function: 'time()'
              message: 'ADR-0007 time comes from the Clock port'
      disallowedMethodCalls:
          -
              method: 'DateTimeImmutable::__construct()'
              message: 'ADR-0007 time comes from the Clock port'
              allowIn: ['src/Infrastructure/SystemClock.php']
  ```
  A breach fails with `Calling time() is forbidden, ADR-0007 time comes from the Clock port.` Also
  `disallowedStaticCalls`, `disallowedClasses` and `disallowedNamespaces`; `allowIn` names the one file that may.
- **"This part must not use that"** (models that must not know persistence, a layer that must not reach an outer one,
  the specs that may use only the public entry): PHPat. See "The architecture rule" below.
- Prefer a PHPStan rule to a PHP_CodeSniffer sniff for anything an ADR needs: a `phpcs:ignore` that no longer matches
  anything passes silently, a stale PHPStan exemption fails.

### 3. An architecture test
For rules about the shape of a layer rather than its dependencies (every handler is `final` and named `...Handler`, every
value object is `readonly`): a PHPat rule in the same rules class, run by the same PHPStan:
```php
#[TestRule]
public function ADR_0011_handlers_are_final_and_named_after_their_command(): Rule
{
    return PHPat::rule()
        ->classes(Selector::implements(CommandHandler::class))
        ->shouldBeFinal()
        ->because('ADR-0011 a handler is one final class per command');
}
```
For a rule that needs the running code (every command has a handler in the container): a PHPUnit test with the ADR in
its name and failure message.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable package with no fixed release**: `composer audit` with the template `php/check-advisories.php` at the
  root (the Composer script `check-advisories` above). Each exemption is one advisory id with its reason, in
  `composer.json`:
  ```json
  "config": {
      "audit": {
          "ignore": {
              "GHSA-xxxx-xxxx-xxxx": "acme/http 2.1 is only called with our own headers. Question for the owner: upgrade now?"
          }
      }
  }
  ```
  An advisory not listed fails, naming its id. Composer passes an ignore that no longer matches any advisory without a
  word; the template fails it, and an ignore without a reason, so the list only shrinks. Never `audit.ignore-severity`,
  `"abandoned": "ignore"`, `"block-insecure": false`, or the audit run with `|| true`.
- **A PHPStan error in one place:** `// @phpstan-ignore <identifier> (<reason>)` on that line, the identifier from the
  error (`[identifier=disallowed.function]` with `--error-format=raw`). A stale one fails ("No error with identifier ... is
  reported on line ..."); with `reportIgnoresWithoutComments: true`, so does one without a reason, and
  `@phpstan-ignore-line` and `@phpstan-ignore-next-line` fail ("Ignoring all errors on a line is not allowed"). Never
  `reportUnmatchedIgnoredErrors: false`, never a lower `level`, never an `ignoreErrors` entry without a `path`, never
  `excludePaths` for code that runs.
- **Today's errors when the checker is first set up:** the baselines (`phpstan-baseline.neon` above,
  `architecture-exceptions.neon` below), never regenerated to absorb a new error.
- **A failing test:** keep it running and expect its failure, with the question for the person:
  ```php
  $this->expectException(\PHPUnit\Framework\ExpectationFailedException::class); // known red: <question for the person>
  ```
  as its first line. It passes while the test is red and fails ("Failed asserting that exception of type ... is thrown")
  the day it goes green, so the mark cannot be forgotten. Never `markTestSkipped` for a red test, never `--exclude-group`,
  `--filter` or an `<exclude>` in `phpunit.xml` or the CI command.
- **A deprecation in one test** (with `failOnDeprecation="true"`): `#[IgnoreDeprecations]` on that test, never
  `failOnDeprecation="false"` for the suite.

## The architecture rule

PHPat (MIT) is the equivalent of the C# architecture analyzer: rules written in PHP, one method per rule named after its
ADR, checked by PHPStan on every run. Today's breaches go in a PHPStan baseline of their own, one entry per file and
breach; a new breach fails naming the rule; an exception that matches nothing any more fails too, so the list can only
shrink.

1. `composer require --dev phpstan/phpstan phpstan/extension-installer phpat/phpat` (without extension-installer, add
   `vendor/phpat/phpat/extension.neon` under `includes:`).
2. Copy `php/architecture/ArchitectureRules.php` to `tests/Architecture/ArchitectureRules.php` (keep the name: a `*Test.php`
   file would be read by PHPUnit as a test), set its namespace to the test folder's (`autoload-dev`), and write one method
   per rule, `#[TestRule]`, its name starting with the ADR, its reason in `because()`:
   ```php
   #[TestRule]
   public function ADR_0004_models_know_nothing_about_how_they_are_stored(): Rule
   {
       return PHPat::rule()
           ->classes(Selector::inNamespace('App\Model'))
           ->shouldNotDependOn()
           ->classes(Selector::inNamespace('App\Store'), Selector::classname(\PDO::class))
           ->because('ADR-0004 models know nothing about how they are stored');
   }
   ```
   `inNamespace` covers the namespace and everything under it; `withFilepath('#/src/Legacy/#', true)` selects by path;
   `->excluding(...)` after the subject leaves part of it out. PHP's own classes count as dependencies, so `\PDO` can be
   forbidden; in a `canOnlyDependOn()` rule list `Selector::isStandardClass()` among the allowed.
3. Register the class and show the rule names, in `phpstan.neon`:
   ```neon
   includes:
       - architecture-exceptions.neon
   parameters:
       phpat:
           show_rule_names: true
   services:
       -
           class: Tests\Architecture\ArchitectureRules
           tags: [phpat.test]
   ```
   and create `architecture-exceptions.neon` holding `parameters:` and `ignoreErrors: []`.
4. Run `vendor/bin/phpstan analyse`. Today's breaches fail, each as
   `ADR0004ModelsKnowNothingAboutHowTheyAreStored: App\Model\Legacy should not depend on App\Store\Db` with the reason
   below it. Write them into the exceptions file once, when every other PHPStan error is fixed or already in
   `phpstan-baseline.neon` (otherwise those land in it too), then run again (green):
   ```
   vendor/bin/phpstan analyse --generate-baseline architecture-exceptions.neon
   grep -c 'identifier: phpat\.' architecture-exceptions.neon; grep -c 'identifier:' architecture-exceptions.neon  # equal
   ```
   Put a first line in it: `# Known breaches when the rules were written. Remove an entry when its file is fixed; never
   add one.` An exception is one file, one rule, one dependency and a count: the same dependency in another file fails,
   another use in the excepted file fails (`is expected to occur 2 times, but occurred 4 times`), and an entry whose
   breach is gone fails (`was not matched in reported errors`, or `occurred only 1 time`).
5. Prove it bites: add a class under the source namespace that uses the forbidden one (fails, naming the rule and the
   dependency), delete it (green); add an entry to the exceptions for a file that does not break the rule (fails, `was
   not matched in reported errors`), delete it (green).
6. Record in the ADR: ``- `analyzer`: `tests/Architecture/ArchitectureRules.php#ADR_0004_models_know_nothing_about_how_they_are_stored` PHPat rule; exceptions: <count> in `architecture-exceptions.neon` ``.

Where the repository already runs deptrac (MIT) for its layers, keep it: a `skip_violations` entry that matches nothing
fails the run (`Skipped violation "..." for "..." was not matched.`). Its rules allow rather than forbid and carry no
message, so name each layer after its ADR (`name: "Model (ADR-0004 models know nothing about storage)"`); the console
formatter prints both layer names with each breach. Do not run both tools on the same rule.

## The ADR meta-check

`php/AdrsAreEnforced/AdrsAreEnforcedTest.php` goes into the existing test folder, its namespace set to that folder's (set
`ADR_FOLDER` at its top). It is a PHPUnit test; Pest runs it as it is. It reads every ADR's status in any common form
(`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`, a `## Status` heading with the value on the next
line, a table row `| **Status** | Accepted |`, `status:` in front matter); an ADR whose status cannot be read fails. For
an accepted ADR it takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format, under
`## <its file name>` in the register `enforced-by.md` in the ADR folder, and fails when there is no line, a line has an
unknown kind, a line names a file that does not exist (`path:line` and `path#Name` are read as `path`), or a
`review-only` line gives no reason. The message names the ADR file. `README.md`, `template*` and the register are not
ADRs. Proposed and superseded ADRs are not checked. The root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder
above the test holding `.git`. Prove it bites: set one accepted ADR's only enforcement line to a file that does not
exist, run `vendor/bin/phpunit --filter AdrsAreEnforcedTest` (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | PHPUnit 12 or 13 (BSD-3-Clause) | Plain classes, attributes (`#[Test]`, `#[DataProvider]`, `#[Group]`), a new instance per test, one test runs from the command line; every PHP tool and framework supports it. Keep Pest (MIT) where it is set up: it is built on PHPUnit and runs PHPUnit test classes, the templates here included |
| Assertions | PHPUnit's own (`assertSame`, `assertEquals` with a diff, `expectException`) | Failure messages show expected and actual; nothing to add. Prefer `assertSame` to `assertEquals`, which compares loosely |
| Test doubles | Hand-written fakes; PHPUnit's `createStub()` and `createMock()` where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). Keep Mockery (BSD-3-Clause) where it is used; do not add Prophecy, which PHPUnit no longer ships |
| HTTP seam, inbound | The framework's in-process client: Symfony `WebTestCase` (`static::createClient()`), Laravel HTTP tests (`$this->getJson(...)`), or a PSR-7 request into the PSR-15 app's `handle()` (Slim, Mezzio) | Drives the real routing, middleware and serialisation without a server or a port |
| HTTP seam, outbound | Symfony `MockHttpClient`, Guzzle's `MockHandler`, Laravel `Http::fake()` | The test says what was sent and what comes back, and an unexpected request fails |
| Database seam | The real engine: testcontainers-php (`testcontainers/testcontainers`, MIT), or the engine as a CI service; with Doctrine, dama/doctrine-test-bundle (MIT) rolls each test back | SQLite standing in for MySQL or PostgreSQL passes queries the real database rejects. Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright Test in TypeScript (`@playwright/test`, Apache-2.0) against the running app; Symfony Panther (MIT) or Laravel Dusk (MIT) where the team wants the browser tests in PHP | One browser tool for every language in the repository |

No common pick here carries a commercial-licence trap except Docker Desktop above.

Red-green: `vendor/bin/phpunit --filter 'APaidUnshippedOrderTest::when_cancelled_it_is_refunded_in_full'` runs one test
(Pest: `vendor/bin/pest --filter "..."`); a scenario also runs by its example id, `vendor/bin/phpunit --group ORD-1`. See it
fail on an assertion (not a `TypeError` or an undefined class) before writing the code.

## Specification by example

Plain PHPUnit, no Gherkin runner, unless people who do not read PHP write the scenarios (then Behat, MIT). The layout is
the standard ADR "how tests are organised"; in PHP:

| Spec | PHPUnit |
|---|---|
| Feature | a folder (namespace) in the one specs folder, `tests/Specs/OrderCancellation/` for `docs/specs/order-cancellation.md` |
| Rule | an optional sub-folder |
| Background (the shared Given) | a test class named as the situation, `final class APaidUnshippedOrderTest extends TestCase`, whose `setUp()` sets up the Given (PHPUnit makes a new instance per test); an abstract base class in the feature folder when several classes share it |
| Scenario | a method named as what happens, `#[Test] public function when_cancelled_it_is_refunded_in_full(): void` |
| Scenario outline | `#[DataProvider('refunds')]` or `#[TestWith([...])]` on the scenario |
| Example id | `#[Group('ORD-1')]` on the scenario method |

The example id is PHPUnit's own `#[Group]` rather than an attribute of our own: nothing to add or load, and
`--group ORD-1` runs exactly that scenario. Only groups shaped like an id (`ORD-1`) are read as ids; other groups stay free
for their usual use. Write scenarios as test classes, also in a Pest repository: a Pest closure has no attributes to read.

The specs use only the public entry of the system (its API or application layer), never its internals or the database: a
PHPat rule (see "The architecture rule"), with `tests/Specs` in PHPStan's `paths`, named after the test-layout ADR:
```php
#[TestRule]
public function ADR_0006_specs_use_only_the_public_entry(): Rule
{
    return PHPat::rule()
        ->classes(Selector::inNamespace('Tests\Specs'))
        ->canOnlyDependOn()
        ->classes(Selector::inNamespace('Tests\Specs'), Selector::inNamespace('App\Application'),
            Selector::inNamespace('PHPUnit'), Selector::isStandardClass())
        ->because('ADR-0006 the specs drive the system through its public entry only');
}
```

Setting it up:
1. A folder `tests/Specs/` with a test suite of its own in `phpunit.xml`
   (`<testsuite name="Specs"><directory suffix="Test.php">tests/Specs</directory></testsuite>`).
2. `php/specs/SpecsMatchTheirExamplesTest.php` into `tests/Specs/` (its namespace set to that folder's; set
   `SPEC_FOLDER`). It fails when an example of an `Agreed` spec has no scenario, a scenario's id is in no spec, two
   scenarios prove one example, a scenario sits in another feature's folder (the folder's name in kebab case against the
   spec's file name: `PayInAWeek` is `pay-in-a-week`, `ImportCSVFile` is `import-csv-file`), or a spec with open
   questions is `Agreed` or already has scenarios. The root is `SPEC_REPOSITORY_ROOT` when set, else the nearest folder
   above it holding `.git`.
3. It also holds the layout: a test method in `tests/Specs/` without an id group, a scenario directly in `tests/Specs/`
   rather than in a feature folder, an id group on the class instead of the method, and a `*Test.php` file there that
   declares no test class each fail it. Only this file itself is exempt.
4. The public-entry rule above.
5. Prove each bites: a scenario without `#[Group('<ID>')]` (fails, "carries no example id"); one directly in
   `tests/Specs/` (fails, "outside a feature folder"); an example added to an agreed spec with no scenario (fails naming
   the example); then remove each.
