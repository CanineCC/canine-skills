# Ruby (Bundler)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

Everything here works on Ruby 3.3 and later (proven on 4.0) with Bundler, in a Rails application or a plain gem. The
meta-checks are plain Ruby files that run under Minitest and under RSpec alike: copy each as `test/<name>_test.rb` in a
Minitest repository or `spec/<name>_spec.rb` in an RSpec one. They read the source with Prism, part of Ruby from 3.3.
Add every tool as a development dependency in the `Gemfile` (`group :development, :test`) and run it with
`bundle exec`, from CI and from the test run.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the check fails naming the decision, remove it, green).

### 1. The type checker, and what Ruby itself refuses
Ruby has no compiler that refuses a breach, so the first rung is a type checker over signatures, plus the few things
the interpreter and the autoloader refuse on their own.
- **Steep with RBS** (both MIT and BSD; RBS is Ruby's own signature language and ships with Ruby). Signatures in `sig/`,
  checked with strict diagnostics:
  ```ruby
  # Steepfile
  target :app do
    signature "sig"
    check "app", "lib"
    configure_code_diagnostics(Steep::Diagnostic::Ruby.strict)
  end
  ```
  Run `bundle exec steep check`. Strict mode reports a `# steep:ignore` that no longer hides anything
  (`Ruby::RedundantIgnoreComment`), so a per-line exemption that is stale fails. Where the repository already runs
  Sorbet, keep it instead of adding a second checker, and know its limit: a `T.unsafe(...)` that is no longer needed
  passes silently (Sorbet has no stale check for it), which is why a new setup takes Steep.
- **The type system.** An ADR about values (an id is never a bare `String`, money is never a `Float`) becomes a class
  with its signature: `class MemberId` with `attr_reader value: String` and `def initialize: (String value) -> void`
  in `sig/member_id.rbs`, and methods that take `MemberId`. Passing a bare string is then
  `Ruby::ArgumentTypeMismatch`. Use `BigDecimal` or integer cents for money.
- **Visibility.** `private_constant :Parser` after a class inside a module makes `Module::Parser` from outside a
  `NameError`; `private` methods for everything outside a class's public entry. Ruby cannot hide a whole folder: rung
  3 does that.
- **Names match files.** Where Zeitwerk loads the code (every Rails application), eager loading fails on a file that
  does not define the constant its path names (`Zeitwerk::NameError: expected file .../orders.rb to define constant
  Shop::Orders`). Run `bin/rails zeitwerk:check` in CI, or `loader.eager_load` in a test for a gem using Zeitwerk.
- **An existing codebase.** Add signatures folder by folder: list in `check` only the folders that have them, and record
  the folders not yet covered as the ADR's exceptions. Never `ignore` a file in the `Steepfile` to make it pass.

### 2. A RuboCop cop (any offense fails the run)
`bundle exec rubocop` exits non-zero on any offense. Keep the default fail level; never pass `--fail-level` higher.
- **Banned APIs** ("never `Time.now`, use the clock", "never `Net::HTTP`, use the client wrapper"): RuboCop has no
  general banned-API cop, so copy `ruby/rubocop/banned_api.rb` (next to this file) to `.rubocop/banned_api.rb`. It
  bans a constant (and everything under it) or a call, and puts the ADR in the message
  (`ADR/BannedApi: Time.now is banned: ADR-0007 time comes from the Clock`):
  ```yaml
  # .rubocop.yml
  require:
    - ./.rubocop/banned_api.rb
  ADR/BannedApi:
    Enabled: true        # stated here, so a .rubocop_todo.yml cannot switch it off
    Exclude: []          # stated here, so a .rubocop_todo.yml cannot exclude files from it
    Banned:
      Time.now: "ADR-0007 time comes from the Clock"
      Net::HTTP: "ADR-0008 outbound HTTP goes through the client wrapper"
      Kernel.sleep: "ADR-0009 waiting goes through the scheduler"
  ```
  `Kernel.sleep` also bans `sleep` without a receiver; `"#method"` bans a method on any receiver. A ban for one
  folder only goes in a `.rubocop.yml` in that folder (see the end of "The architecture rule"). The settings in
  `.rubocop.yml` override the `.rubocop_todo.yml` it inherits from: without `Enabled: true` and `Exclude: []`,
  `rubocop --auto-gen-config` writes the cop off for every file that breaks it, and the ban stops biting.
- **Built-in cops** the ADRs need (`Security/Eval`, `Security/MarshalLoad`, `Lint/...`, and `rubocop-rails` cops such
  as `Rails/TimeZone`): name each in `.rubocop.yml` with `Enabled: true` and `Exclude: []` for the same reason.
- **"This part must not use that"** (models that must not know the HTTP client, a feature folder that must not reach
  into another): the architecture test. See "The architecture rule" below.

### 3. An architecture test
For rules over a part of the code: `ruby/architecture_test.rb`, which reads `architecture-rules.txt` (see "The
architecture rule"). For rules about structure that are not about one constant (every job class lives in
`app/jobs`, every command has a handler), a plain test in the same framework that loads the code
(`Rails.application.eager_load!` or `Zeitwerk::Loader.eager_load_all`), walks `ObjectSpace.each_object(Class)` or
`Module#constants`, and asserts the rule, with the ADR in the test name and the failure message.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable gem with no fixed release**: OSV-Scanner (Apache 2.0, no API key; install the release binary for the
  platform from the project's GitHub releases and check it against the published SHA256SUMS) over `Gemfile.lock`,
  with the template `ruby/check-advisories.sh` at the root: `sh check-advisories.sh` (or
  `sh check-advisories.sh -L Gemfile.lock -L engines/x/Gemfile.lock`). Each exemption is one advisory id in
  `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "GHSA-r5jw-62xg-j433"
  effectiveUntil = 2027-03-01
  reason = "kaminari 1.2.0: the affected helper is not used here. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id; after `effectiveUntil` it fails again. OSV-Scanner only warns ("has
  unused ignores", exit 0) when an ignore no longer matches; the template makes that fail, so the list only shrinks.
  bundler-audit (GPL-3.0-or-later) passes a stale `--ignore` or `.bundler-audit.yml` entry with exit 0, so use the
  template for the gate. Never ignore by gem, add an ignore without an advisory id and a reason, or run the scan with
  `|| true`.
- **A RuboCop offense in one place:** `# rubocop:disable Dept/CopName -- <reason>` at the end of that line (or a
  `disable`/`enable` pair around a few lines). `Lint/RedundantCopDisableDirective` (on by default; never turn it off)
  fails a disable that no longer hides anything. Never add the cop to `Exclude`, set `Enabled: false`, raise
  `--fail-level`, or pass `--except`.
- **Today's RuboCop offenses when RuboCop is first added** (not the ADR cops above, which never go there): the
  per-file list `.rubocop_todo.yml` from `bundle exec rubocop --auto-gen-config --no-exclude-limit --no-offense-counts
  --no-auto-gen-timestamp`. RuboCop never reports a stale entry there, so CI runs that same command and then
  `git diff --exit-code .rubocop_todo.yml`: a fixed file whose entry is still listed, or a new one, fails until the
  regenerated file is committed, so the list only shrinks. Without `--no-exclude-limit` a cop with more than 15 files
  is switched off whole: never.
- **A type error in one place:** `# steep:ignore <DiagnosticId>` at the end of that line, with the reason in a comment
  above. Strict diagnostics fail it when stale. Never lower the diagnostics level, `ignore` a path in the `Steepfile`,
  or leave a file out of `check` to make it pass.
- **A failing test:** RSpec, `it "...", pending: "<the question for the person>"` on that one example: it still runs,
  and fails ("Expected pending ... to fail") the day it passes, so the mark cannot be forgotten. Minitest,
  `skip("<the question for the person>")` as the first line of that one test; it shows as a skip in every run, so
  count skips in CI. Never `xit` without a reason, `--exclude-pattern`, a narrowed `--pattern` or `-n "/^(?!...)/"` in
  the configuration or the CI command.
- **An architecture rule:** one line per file and constant in `architecture-exceptions.txt`, never a folder.

## The architecture rule

The ecosystem's standard tool, packwerk, does not fit this job: it needs Rails (it loads `railties`), it checks
dependencies between packages of the application's own code only (it cannot forbid `Net::HTTP` or another gem), its
message cannot name an ADR, and a `package_todo.yml` entry that no longer matches passes `packwerk check` with exit 0.
Where a Rails application already uses packwerk for its packages, keep it, and add this rule for the rest.

`ruby/architecture_test.rb` makes "this part must not use that" a failing test with the ADR in the message.

1. Copy `ruby/architecture_test.rb` to `test/architecture_test.rb` (Minitest) or `spec/architecture_spec.rb` (RSpec).
   On Ruby older than 3.3 add `gem "prism"` to the test group.
2. Write the rules in `architecture-rules.txt` at the root, one per line, each naming its ADR after `#`:
   ```
   forbid path:app/models/ -> Net::HTTP                 # ADR-0004 models make no network calls
   forbid path:lib/shop/domain/ -> Shop::Store          # ADR-0002 the domain knows nothing about storage
   forbid ns:Shop::Billing -> Shop::Shipping            # ADR-0005 billing and shipping meet only through events
   forbid path:app/ -> Time.now                         # ADR-0007 time comes from the clock (here, by folder)
   ```
   `path:` matches files by their path from the root (a folder ending in `/`, or one file); `ns:` matches code inside
   a module or class by its full name, wherever the file is. The right-hand side is a constant (that module or class
   and everything under it) or `Constant.method`. A reference counts wherever it is written (a call, `.new`, a
   superclass, a `rescue`, an argument) and is resolved the way Ruby resolves it: `Store::Db` inside `module Shop` is
   `Shop::Store::Db` when the repository defines `Shop::Store`. A use the rule forbids is `ARCH001`. A line that cannot
   be read, or names no ADR, is `ARCH003`; a rule whose `path:` or `ns:` matches no file is `ARCH004`.
3. Run the test. Today's breaches fail. Turn them into the baseline in one line, then run again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     bundle exec rspec spec/architecture_spec.rb 2>&1 | grep -oE 'ARCH001: [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001: ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   (Minitest: `bundle exec ruby -Itest test/architecture_test.rb` in place of the `rspec` command.) An exception is one
   file and one constant (`app/models/legacy.rb -> Net::HTTP::Get`): a new constant used in that file still fails, and so
   does the same constant in another file. An exception that matches nothing any more is `ARCH002`, so the list can
   only shrink.
4. Prove it bites: add a file under a forbidden path that uses a forbidden constant (fails with `ARCH001` and the ADR),
   delete it (green); add an exception line for a file and constant that are not used (`ARCH002`), delete it (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` forbid ...; exceptions: <count>``.

It reads constants as written. It cannot see a constant named in a string (`const_get`, `constantize`,
`class_name: "..."`) or a method called through `send`; where a rule must hold against those, ban them in that folder
with the `ADR/BannedApi` cop: a `.rubocop.yml` in the folder with `inherit_from: ../../.rubocop.yml` (the path to the
root's) and its own `Banned` entries, such as `"#const_get": "ADR-0004 ..."` (`#method` bans it on any receiver).
RuboCop uses the nearest `.rubocop.yml`, and merges the folder's `Banned` entries with the root's.

## The ADR meta-check

`ruby/adrs_are_enforced_test.rb` goes into the existing test folder, as `test/adrs_are_enforced_test.rb` or
`spec/adrs_are_enforced_spec.rb` (set `ADR_FOLDER` at its top). It reads every ADR's status in any common form
(`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`, a `## Status` heading with the value on the next
line, a table row `| **Status** | Accepted |`, `status:` in front matter); an ADR whose status cannot be read fails.
For an accepted ADR it takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format, under
`## <its file name>` in the register `enforced-by.md` in the ADR folder, and fails when there is no line, a line has an
unknown kind, a line names a file that does not exist (`path:line` and `path#Name` are read as `path`), or a
`review-only` line gives no reason. `README.md`, `template*` and the register are not ADRs. Proposed and superseded
ADRs are not checked. The root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder above the test holding
`.git`. Prove it bites: set one accepted ADR's only enforcement line to a file that does not exist, run the test (fails
naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works: keep RSpec where it runs RSpec, Minitest where it runs Minitest.
Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | Minitest (MIT), the default of Rails and bundled with Ruby | Plain classes and methods, a new instance per test, `setup` instead of nested contexts, nothing to learn beyond Ruby; one test runs from the command line. RSpec (MIT) is as good where it is already used: its `instance_double` and `pending` are the best of their kind |
| Assertions | Minitest's `assert_equal expected, actual`, `assert_raises`, `assert_in_delta`; RSpec's `expect(...).to eq` | Failure messages show expected and actual. `assert_equal nil, x` fails from Minitest 6: write `assert_nil` |
| Test doubles | Hand-written fakes (a small class or `Struct`); where a library is wanted, rspec-mocks `instance_double` or the minitest-mock gem (Minitest 6 moved `Minitest::Mock` out of minitest) | Mock only what crosses a process boundary (network, clock, randomness, a paid API). `instance_double` fails a call to a method the real class does not have; a plain double passes it silently |
| HTTP seam, inbound | Rack::Test (MIT), Rails integration tests (`ActionDispatch::IntegrationTest`) or request specs | Drive the real routing, middleware and controllers in process, no server or port |
| HTTP seam, outbound | WebMock (MIT) with `WebMock.disable_net_connect!(allow_localhost: true)` | Fails on any request a test did not stub, and lets the test assert what was sent. VCR from version 6 is under the Hippocratic License 2.1 as well as MIT: not an open-source licence, have it checked before relying on it; WebMock alone does the job |
| Database seam | The real database engine (the production PostgreSQL or MySQL version), started by the CI service or Docker Compose; Rails tests in a transaction per test | SQLite standing in passes queries the real engine rejects. testcontainers-core for Ruby has had no release since February 2024: prefer the CI service. Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | The front end's own Playwright in TypeScript when there is one; otherwise Rails system tests with Capybara (MIT) and capybara-playwright-driver (MIT) | One browser tool for every language in the repository. Capybara's last release was January 2024: check it against the Rails version in use; the Playwright driver had a release in November 2026 |

Red-green: one test runs with `bin/rails test test/models/order_test.rb:12` (Rails), `bundle exec ruby -Itest
test/order_test.rb -n test_ORD_1_when_cancelled_it_is_refunded` or `bundle exec minitest test/order_test.rb:12`
(Minitest 6), or `bundle exec rspec spec/order_spec.rb:12` (RSpec). See it fail on an assertion (not a `NameError` or
`LoadError`) before writing the code.

## Specification by example

Plain Minitest or RSpec, no Gherkin runner, unless people who do not read Ruby write the scenarios (then Cucumber, MIT).
The layout is the standard ADR "how tests are organised"; in Ruby:

| Spec | Minitest | RSpec |
|---|---|---|
| Feature | a folder in `test/specs/`, `test/specs/order_cancellation/` for `docs/specs/order-cancellation.md` | a folder in `spec/specs/`, the same naming |
| Rule | an optional sub-folder | an optional sub-folder |
| Background (the shared Given) | a class named as the situation, `class APaidUnshippedOrderTest < Minitest::Test`, whose `setup` sets up the Given (a new instance per test) | a `describe "a paid, unshipped order"` with its `let` and `before` |
| Scenario | a method named as what happens | an `it` named as what happens |
| Scenario outline | one test that loops over a table of rows, an assertion per row with the row in its message | one `it` that loops over the rows, or a `rows.each do` block around one `it` with the row in its description |
| Example id | the test name's prefix: `def test_ORD_1_when_cancelled_it_is_refunded_in_full` (with Rails, `test "ORD-1 when cancelled ..." do`) | metadata on the example: `it "is refunded in full when cancelled", example: "ORD-1" do` |

RSpec metadata keeps the description a sentence, and `rspec --tag example:ORD-1` runs one example's scenario. Minitest
has no metadata, so the id is the fixed start of the name (`ORD_1` for `ORD-1`). A feature folder maps to its spec by
name: `order_cancellation` and `OrderCancellation` are `order-cancellation.md`, `ImportCSVFile` is `import-csv-file.md`.

The specs import only the public entry of the system (its service objects, its HTTP API through Rack::Test or request
specs), never its internals or the database: an architecture rule, `forbid path:spec/specs/ -> Shop::Internal  # ADR-nnnn
specs use only the public entry`, with the internal modules on the right, one line each.

Setting it up:
1. The specs folder `test/specs/` (Minitest) or `spec/specs/` (RSpec), one folder per feature. Make sure the test
   command runs it: `bin/rails test` and `rake test` take `test/**/*_test.rb`, RSpec takes `spec/**/*_spec.rb`.
2. `ruby/specs/specs_match_their_examples_test.rb` into the root of the specs folder, as
   `specs_match_their_examples_test.rb` or `specs_match_their_examples_spec.rb` (set `SPEC_FOLDER`). It fails when an
   example of an `Agreed` spec has no scenario, a scenario's id is in no spec, two scenarios prove one example, a
   scenario sits in another feature's folder, or a spec with open questions is `Agreed` or already has scenarios. It
   also holds the layout: a test in the specs folder without an example id, or a scenario directly in the specs folder
   rather than in a feature folder, fails it. Only this file itself is exempt. The root is `SPEC_REPOSITORY_ROOT` when
   set, else the nearest folder above it holding `.git`.
3. The public entry only: the architecture rule above, named after the test-layout ADR.
4. Prove each bites: a scenario without an example id (the meta-check fails naming the test and its line); one
   directly in the specs folder (fails, outside a feature folder); an example added to an agreed spec with no scenario
   (fails naming the example); then remove each.
