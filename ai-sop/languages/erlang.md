# Erlang (OTP and rebar3)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the build or the test run fails naming the decision, remove it, green). Erlang checks little at compile time: a call to
a function that does not exist compiles and fails at run time. The first rung is therefore the compiler together with
OTP's own xref and Dialyzer, each run by rebar3 and each failing the build.

### 1. The compiler, xref and Dialyzer
Configure `rebar.config` at the root (an umbrella: its root):
```erlang
{erl_opts, [debug_info, warnings_as_errors]}.
{xref_checks, [undefined_function_calls, undefined_functions, deprecated_function_calls]}.
{dialyzer, [{warnings, [unmatched_returns, error_handling, unknown]}]}.
```
Run `rebar3 compile`, `rebar3 xref` and `rebar3 dialyzer` in CI and before each commit; each exits non-zero on any
finding. Leave `locals_not_used` out of `xref_checks`: the compiler already fails an unused function, and xref would
still fail the one function exempted below.
- **Exports.** Only the functions in `-export` can be called from another module, and a call to anything else fails
  `rebar3 xref` (`orders:owner/0 calls undefined function members:unwrap/1`). Export only a module's entry; never
  `-compile(export_all)` outside tests.
- **Applications as layers.** In an umbrella, each layer is its own OTP application under `apps/`, with the applications
  it may use in the `applications` list of its `.app.src`. Nothing in OTP fails a call into an application that is not
  listed, so lock the layers with the architecture rule below (`forbid path:apps/shop_domain/ -> shop_store*`).
- **The type system.** An ADR about values (an id is never a bare binary, money is never a float) becomes an opaque type
  with one constructor, and Dialyzer fails code that builds or reads it by hand:
  ```erlang
  %% ADR-0003 a member id is never a bare binary: only parse/1 makes one.
  -module(members).
  -export([parse/1, find/1]).
  -export_type([id/0]).
  -opaque id() :: {member_id, binary()}.
  -spec parse(binary()) -> id().
  parse(B) when is_binary(B) -> {member_id, B}.
  ```
  Passing a binary where an `id()` is wanted is then `The call members:find(Name :: binary()) does not have an opaque
  term of type members:id() as 1st argument`. Give every exported function a `-spec`.
- **Retiring an API of your own.** Mark it `-deprecated([{old_find, 1, "ADR-0009 use find/1"}])`; every call to it then
  fails `rebar3 xref` (`calls deprecated function members:old_find/1`). Leave `deprecated_functions` out of
  `xref_checks`: it fails on the declaration itself.

### 2. A linter rule set to fail
- **Banned functions** ("never `erlang:system_time/1`, use the clock module", "never `os:cmd/1`") and **modules a part
  must not call**: the architecture rule below, which names the ADR in its message and has a shrink-only exceptions
  list (`forbid path:apps/ -> erlang:system_time/1  # ADR-0007 time comes from the clock module`). Elvis's `no_call` can
  ban a function too, but its message cannot name the ADR: use the architecture rule.
- **Style rules the ADRs need** (no debug output, no `catch` expressions, no `if`, naming): Elvis through the rebar3
  plugin (rebar3_lint, MIT; elvis_core, Apache-2.0). `rebar3 lint` exits non-zero on any finding. On an existing
  repository list the rules one at a time, each with its red start handled, rather than a whole ruleset:
  ```erlang
  %% rebar.config
  {project_plugins, [{rebar3_lint, "6.0.0"}]}.
  %% elvis.config at the root
  %% ADR-0010 no debug output in shipped code.
  [{config, [#{files => ["src/*.erl", "apps/**/src/*.erl"],
               rules => [{elvis_style, no_debug_call, #{}}]}]}].
  ```
  Elvis messages name the rule, not the ADR: write the ADR in a comment above the rule.

### 3. An architecture test
For rules over a whole layer that are not about calls (every module under `apps/shop_web/src/handlers/` implements
`cowboy_handler`, every `gen_server` has a `-spec` on its API): an EUnit test that reads the compiled modules
(`beam_lib:chunks(Beam, [attributes])`, or the abstract code as `architecture_tests.erl` does), with the ADR in the
test's name and failure message. Call rules belong to the architecture rule below.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change, a supervisor restarting a crashed
worker): a test at the seam that shows it, named after the decision.

## A build red before the setup

Exempt the named item, never the class. None of these tools fails on an exemption that no longer exempts anything
(each was run with one: rebar3 compile, rebar3 dialyzer, rebar3 xref and rebar3 lint all pass), so every exemption is
also a line in `warning-exemptions.txt` at the root, checked by the template `erlang/warning-exemptions/`: an exemption
not listed fails, and a line whose exemption is gone fails, so the list only shrinks.
- **A vulnerable package with no fixed release.** OSV-Scanner (Apache-2.0) does not read `rebar.lock`, so rebar3_sbom
  (BSD-3-Clause) writes the dependencies as a CycloneDX SBOM first, and the template `erlang/check-advisories.sh` at the
  root runs both:
  ```erlang
  {project_plugins, [{rebar3_sbom, "0.8.0"}]}.
  ```
  ```
  sh check-advisories.sh
  ```
  Each exemption is one advisory id in `osv-scanner.toml` at the root:
  ```toml
  [[IgnoredVulns]]
  id = "EEF-CVE-2026-117666"
  effectiveUntil = 2027-03-01
  reason = "ssl_verify_fun 1.1.5 is pinned by <package>; upgrading needs <what>. Question for the owner: upgrade now?"
  ```
  An advisory not listed fails, naming its id; after `effectiveUntil` it fails again. OSV-Scanner only warns ("has unused
  ignores", exit 0) when an ignore no longer matches; the template makes that fail too. Never ignore by package, add an
  ignore without an id and a reason, or run the scan with `|| true`. Where a fixed release exists, take it
  (`rebar3 upgrade <package>`).
- **A compiler warning in one place:** `-compile({nowarn_unused_function, [{helper, 1}]})` in that module, naming the
  function (a name that no longer exists fails to compile; one that is used again passes, so it is listed). Never a
  `nowarn_*` option in `erl_opts`, never a bare `-compile(nowarn_unused_function)` (the whole module), never removing
  `warnings_as_errors`.
- **A Dialyzer warning in one place:** `-dialyzer({nowarn_function, [f/1]})` in that module. Never a `no_*` option in the
  `dialyzer` warnings of `rebar.config`, never a module-wide `-dialyzer(no_return)`.
- **An xref finding in one place:** `-ignore_xref([{shop_plugin, start, 1}])` in that module. Never `xref_ignores` in
  `rebar.config` and never dropping a check from `xref_checks`.
- **An Elvis finding in one module:** `ignore => [shop_console]` on that one rule. Never `disable` on the rule, an
  `ignore` for a whole config section, or dropping the files from `files`.
- **A failing test:** in Common Test, return `{skip, "<the question for the person>"}` from that one case. EUnit has no
  skip: rename that one function's suffix from `_test` to `_skipped` and write the question in a comment above it
  (`grep -rn '_skipped()' test` lists them). Never leave a module or folder out of the run (`eunit_tests`, `--module`
  or `--dir` in CI).

Setting up the list (`warning_exemptions_are_listed_tests.erl` into the test folder, `warning-exemptions.txt` to the
root): the test fails on every exemption already in the code. Turn them into the baseline in one line, with the ADR that
adopts the list, then give each line its reason when it is next touched:
```
adr=ADR-0042
{ cat warning-exemptions.txt
  rebar3 eunit --module=warning_exemptions_are_listed_tests 2>&1 \
    | sed -nE 's/^([^ ]+) holds the exemption (.+) ([0-9]+) time\(s\) more than .*/\3 \1: \2/p' \
    | while read -r n rest; do for _ in $(seq "$n"); do echo "$rest  # $adr present when this list was written"; done; done
} > warning-exemptions.new && mv warning-exemptions.new warning-exemptions.txt
```
A line reads `src/shop_legacy.erl: nowarn_unused_function  # ADR-0007 <why>`; what counts is described at the top of the
test.

## The architecture rule

`erlang/architecture_tests.erl` makes "code under path P (or in module M) must not call X" a failing test with the ADR
in the message. It uses OTP only and runs with the other tests (`rebar3 eunit`).

1. Copy `erlang/architecture_tests.erl` into the `test/` folder of the application (an umbrella: of one application).
   It reads every compiled module on the code path whose source lies under the repository root, test modules included,
   skipping `_build` and folders starting with `.`, from the abstract code that `debug_info` keeps (on by default in
   rebar3; a module without it fails with `ARCH003`). The root is `ARCHITECTURE_REPOSITORY_ROOT` when set, else the
   nearest folder above the test holding `.git`.
2. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:apps/shop_domain/ -> shop_store*        # ADR-0002 the domain knows nothing of how it is stored
   forbid path:apps/shop_domain/ -> epgsql*            # ADR-0002 the domain knows nothing of how it is stored
   forbid module:shop_store* -> os:cmd                 # ADR-0005 the store never runs a shell command
   forbid path:apps/ -> erlang:system_time/1           # ADR-0007 time comes from the clock module
   ```
   `path:` matches source files by their path from the repository root, `module:` by the module's name (a trailing `*`
   matches every module starting with what comes before it). The right-hand side is a module (any of its functions),
   `module:function` (any arity), `module:function/arity`, or a prefix ending in `*`. A use is a call written with the
   module's name, a `fun M:F/A`, a call to an `-import`ed function, and a call to an auto-imported built-in
   (`spawn(...)` is `erlang:spawn/1`). A call through a variable or `apply/3` is not seen. A breach names file and line:
   `ARCH001 apps/shop_domain/src/order.erl:12 must not use shop_store* (ADR-0002 ...), calls shop_store_pg:save/1`. A
   line that cannot be read, or names no ADR, is `ARCH003`.
3. Run `rebar3 eunit --module=architecture_tests`. Today's breaches fail. Turn them into the baseline in one line, then
   run again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     rebar3 eunit --module=architecture_tests 2>&1 | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one target as the rule writes it: another target used by that file still fails, and so
   does the same target in another file. An exception that matches nothing any more is `ARCH002`, so the list can only
   shrink.
4. Prove it bites: add a module under a forbidden path that calls a forbidden target (fails with `ARCH001` and the ADR),
   delete it (green); add a line to the exceptions for a file and target that are not used (`ARCH002`), delete it
   (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `test/architecture_tests.erl`; exceptions: <count>``.

## The ADR meta-check

`erlang/adrs_are_enforced_tests.erl` goes into the `test/` folder next to the architecture rule (set `ADR_FOLDER` at its
top). It reads every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`,
a `## Status` heading with the value on the next line, a table row `| **Status** | Accepted |`, `status:` in front
matter); an ADR whose status cannot be read fails. For an accepted ADR it takes the lines under its "## Enforced by", or,
for an adopted ADR kept in its own format, under `## <its file name>` in the register `enforced-by.md` in the ADR folder,
and fails when there is no line, a line has an unknown kind, a line names a file that does not exist (the first path in
backticks; `path:line` and `path#Name` are read as `path`), or a `review-only` line gives no reason. `README.md`,
`template*` and the register are not ADRs. Proposed and superseded ADRs are not checked. The root is
`ADR_REPOSITORY_ROOT` when set, else the nearest folder above the test holding `.git`. Prove it bites: set one accepted
ADR's only enforcement line to a file that does not exist, run `rebar3 eunit --module=adrs_are_enforced_tests` (fails
naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Unit tests | EUnit (part of OTP) | Plain functions named `..._test`, no setup to learn, one test runs from the command line, what most rebar3 projects already have |
| Integration tests | Common Test (part of OTP) | Suites that start the real applications once per suite or group, with `init_per_suite`/`end_per_suite`; one case runs from the command line; HTML logs per case |
| Assertions | EUnit's `?assertEqual`, `?assertMatch`, `?assertError`; in Common Test the same macros from `-include_lib("stdlib/include/assert.hrl")` | Failure messages show the expression, the expected and the actual value |
| Property tests | PropEr, where a rule holds for all inputs (encoders, parsers, state machines) | Plain Erlang generators, shrinks a failing input to the smallest. GPL-3.0: keep it a test-only dependency (`{profiles, [{test, [{deps, [proper]}]}]}`), never in a release. Quviq QuickCheck needs a paid licence |
| Test doubles | Hand-written fake modules, passed in as a module name (an argument or application env); meck (Apache-2.0) only for a module across a process boundary you cannot pass in | Mock only what crosses a process boundary (network, clock, randomness, a paid API). meck replaces a module for the whole node: unload it in the fixture's teardown and do not run those tests in parallel |
| HTTP seam, inbound | Common Test starting the real application with its listener on port 0, called with OTP's `httpc` (inets) or gun | Drives the real routing, handlers and encoding |
| HTTP seam, outbound | A listener the test starts as the remote (a Cowboy handler on port 0, or inets `httpd`), its URL given to the client under test | The test sees what was sent and fails on an unexpected path |
| Database seam | The real database engine (a container or a local server the suite starts), reached from Common Test with the production driver (epgsql for PostgreSQL), a database per run | A fake or an in-memory table passes queries the real database rejects. On a developer machine, Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright through the front end's own TypeScript | One browser tool for every language in the repository |

Red-green: `rebar3 eunit --test=shop_order_tests:a_paid_order_cancelled_is_refunded_test` runs one EUnit test;
`rebar3 ct --suite=test/shop_api_SUITE --case=a_paid_order_cancelled_is_refunded` runs one Common Test case. See it fail
on an assertion (not a compile error or an `undef`) before writing the code.

## Specification by example

Plain EUnit, no Gherkin runner, unless people who do not read Erlang write the scenarios. The layout is the standard ADR
"how tests are organised"; in Erlang:

| Spec | EUnit |
|---|---|
| Feature | a folder under `test/specs/` named as its spec: `test/specs/order_cancellation/` for `docs/specs/order-cancellation.md` (`order-cancellation` and `OrderCancellation` are read the same) |
| Rule | an optional module per rule in the feature folder (`order_cancellation_refunds_tests.erl`); module names are global, so prefix each with its feature |
| Background (the shared Given) | a function in the scenario module that each scenario calls first, `a_paid_unshipped_order()`, or an EUnit fixture (`{setup, ...}`, `{foreach, ...}`) |
| Scenario | a test function named after its example id and the situation, `ord_1_a_paid_unshipped_order_cancelled_is_refunded_in_full_test()` |
| Scenario outline | a generator, `ord_2_..._test_()`, returning one `?_assertEqual` per row |
| Example id | the start of the function's name: the id in lower case with `_` for the dash (`ord_1_` is ORD-1) |

Erlang has no annotations on functions, so the id is the name's prefix: the compiler keeps it, `rebar3 eunit --test=
order_cancellation_tests:ord_1_a_paid_unshipped_order_cancelled_is_refunded_in_full_test` runs it, and
`grep -rn 'ord_1_' test/specs` finds it.

Erlang has no module visibility, so the specs calling only the public entry of the system (its API modules, never the
internals or the database) is an architecture rule. Give the internals a common prefix and forbid it in one line:
`forbid path:test/specs/ -> shop_db_*  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. A folder `test/specs/` with one folder per feature, compiled and run with the other tests by this in `rebar.config`
   (without it rebar3 stops at `Module ... not found in project`):
   ```erlang
   {profiles, [{test, [{extra_src_dirs, [{"test", [{recursive, true}]}]}]}]}.
   ```
2. `erlang/specs/specs_match_their_examples_tests.erl` into `test/specs/` (set `SPEC_FOLDER` and `SCENARIO_FOLDER`). It
   reads every `.erl` file under the scenario folder and fails when an example of an `Agreed` spec has no scenario, a
   scenario's id is in no spec, two scenarios prove one example, a scenario sits in another feature's folder, or a spec
   with open questions is `Agreed` or already has scenarios. The root is `SPEC_REPOSITORY_ROOT` when set, else the
   nearest folder above it holding `.git`.
3. The same test holds the layout: a test function under `test/specs/` whose name carries no example id (`ord1_...`
   included), and a test function in a module directly in `test/specs/` rather than in a feature folder, fail it. Only
   `specs_match_their_examples_tests` itself is exempt.
4. Prove each bites: a scenario without an id (fails naming the file and function); one in a module directly in
   `test/specs/` (fails, outside a feature folder); an example added to an agreed spec with no scenario (fails naming
   the example); then remove each.
