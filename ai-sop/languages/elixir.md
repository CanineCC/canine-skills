# Elixir (Mix and Hex)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the build or the test run fails naming the decision, remove it, green). Proven on Elixir 1.20 with Erlang/OTP 28; on an
older Elixir the type checks below may not fire: prove them on the version the repository uses.

### 1. The compiler itself
- **Warnings are errors.** In `mix.exs`, `elixirc_options: [warnings_as_errors: true]` in `project/0`, and in CI
  `mix compile --warnings-as-errors` and `mix test --warnings-as-errors` (the second covers the test files). Every rung-1
  rule below is a warning that this turns into a failed build.
- **Layers as applications.** A layer that must not know another is its own application (an umbrella app under `apps/`,
  or a Mix project used as a `path:` dependency) without a dependency on it. A call into an application that is not in
  `deps` is `Billing.charge/1 is undefined (module Billing is not available or is yet to be defined)`, an error under
  `--warnings-as-errors`. The strongest and cheapest rule Elixir has. Where the code already has the layers as
  applications, lock the dependencies with `lock-boundaries` so nobody adds one.
- **Visibility.** `defp` for everything that is not the module's entry. Elixir has no private modules: `@moduledoc false`
  only hides a module from the docs. "Only the entry module may be called from outside" is the architecture rule below.
- **The type system.** An ADR about values (an id is never a bare string, money is never a float) becomes a struct with
  `@enforce_keys` and one constructor, and the functions that take it match the struct in their head:
  ```elixir
  defmodule Shop.MemberId do
    @moduledoc "A member id (ADR-0003 an id is never a bare string)."
    @enforce_keys [:value]
    defstruct [:value]

    def parse(s) when is_binary(s), do: %__MODULE__{value: s}
    def find(%__MODULE__{value: v}), do: v
  end
  ```
  The type checker then refuses a string where the struct is wanted, across applications too:
  `incompatible types given to Shop.MemberId.find/1 ... given types: binary() but expected one of: %Shop.MemberId{}`. It
  only knows a type it can infer (from a guard, a pattern or a literal); a value of unknown type passes, so guard the
  entry points (`when is_binary(name)`).
- **Compile-time cycles.** `mix xref graph --format cycles --label compile-connected --fail-above 0` in CI fails on a
  cycle that makes one change recompile many files. Use it where the code has none today; the count is for the whole
  project, so there is no per-cycle exemption.

### 2. A linter rule set to error
- **Credo** (MIT) with `mix credo --strict` in CI: its checks for consistency, readability and known mistakes
  (`Credo.Check.Warning.IoInspect`, `Dbg`, `UnsafeToAtom`, `ApplicationConfigInModuleAttribute`). Set what an ADR needs
  in `.credo.exs` (`mix credo gen.config` writes it), the ADR in a comment above the line:
  ```elixir
  # ADR-0006 no debugging output in shipped code
  {Credo.Check.Warning.IoInspect, []},
  # ADR-0008 a module is a unit a reader can hold in their head
  {Credo.Check.Refactor.ModuleDependencies, [max_deps: 12]},
  ```
  Credo does not report a `# credo:disable-for-...` comment that no longer suppresses anything: the template
  `elixir/lint_exemptions_test.exs` holds every such comment to a list (see "A build red before the setup").
- **Banned APIs** ("never `DateTime.utc_now`, use the clock", "never `System.cmd` outside the runner"): Credo bans
  modules only (`Credo.Check.Warning.ForbiddenModule`) and its exemptions cannot fail when stale, so write a ban as a
  line of the architecture rule over the folders that hold the code: `forbid path:lib/ -> DateTime.utc_now  # ADR-0007
  time comes from the Clock`. One mechanism, named ADR, shrink-only exceptions.
- **Dialyzer** (dialyxir, Apache-2.0) where the repository already runs it; a new repository relies on the compiler's
  type checks instead. Exemptions go in `.dialyzer_ignore.exs`, one per file and warning (`{"lib/shop/legacy.ex",
  :invalid_contract}`), with `dialyzer: [ignore_warnings: ".dialyzer_ignore.exs", list_unused_filters: true]` in
  `project/0`: a filter that no longer matches a warning then fails the run (`unused filters present`, exit 1).

### 3. An architecture test
- **"This part must not use that"** inside one application, by folder or module (a domain that must not know the repo, a
  web layer that must not reach past the context's entry): the `architecture_test.exs` template in `elixir/` next to this
  file. See "The architecture rule" below.
- **Conventions over a whole layer** (every context module has a `@moduledoc`, every Oban worker sets `max_attempts`,
  every schema lives under `schemas/`): an ExUnit test that reads the compiled modules (`:application.get_key(:shop,
  :modules)`, `Code.fetch_docs/1`, `mod.__info__(:functions)`) or the source (`Code.string_to_quoted/2`), named after
  the decision, with the ADR in its failure message.
- Boundary (MIT) declares allowed dependencies between top-level modules and fails on a stale `dirty_xrefs` entry, but
  its messages name no decision and it checks module groups, not folders, functions or test files. Keep it where the
  repository already uses it; do not add it next to the architecture rule.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it, named
after the decision.

## A build red before the setup

Exempt the named item, never the class:
- **A vulnerable or retired Hex package with no fixed release.** `mix hex.audit` (Hex 2.7 or later, `mix local.hex`)
  fails on every locked package with a security advisory or a retirement. Ignore one advisory by its id (the primary id
  or any alias: `EEF-CVE-...`, `CVE-...`, `GHSA-...`) in `project/0` of `mix.exs`, with the reason in a comment:
  ```elixir
  hex: [
    # idna 6.1.1 through hackney: no fixed hackney release takes idna 7 yet; check again at the next upgrade
    ignore_advisories: ["EEF-CVE-2026-117678"]
  ]
  ```
  Run it as `mix hex.audit --check-unused-ignores`: an ignore that matches no advisory any more then fails the run
  (`does not match any advisory for the locked dependencies and can be removed`, exit 1), so the list only shrinks;
  without the flag it only warns. A retired version (the maintainers withdrew it; `mix hex.info <package>` marks it
  `(retired)`) is ignored the same way, pinned to that version, with the reason in a comment:
  `ignore_retirements: [plug: "1.20.1"]`. The same flag fails the run once the package is upgraded and the entry is left
  (`ignore_retirements entry plug 1.20.1 (set in mix.exs) does not match any retired locked dependency and can be
  removed`). Never the bare package name (`[:plug]`): it would also hide every later retired version. Never set `HEX_IGNORE_ADVISORIES` or `HEX_IGNORE_RETIREMENTS` in CI, never drop the audit step
  or run it with `|| true`.
- **A compiler warning in one place.** The compiler has no per-line exemption: fix the line. The one per-item switch,
  `@compile {:no_warn_undefined, Mod}` for a module of an optional dependency, goes in the module that calls it and in
  the list below. Never remove `--warnings-as-errors` or `warnings_as_errors: true`.
- **A Credo finding in one place.** `# credo:disable-for-next-line Credo.Check.Refactor.Nesting` above that line, naming
  the one check, plus a line in `lint-exemptions.txt` at the root: copy `elixir/lint_exemptions_test.exs` to the test
  folder and `elixir/lint-exemptions.txt` to the root. One line per exemption:
  ```
  lib/shop/legacy/import.ex: Credo.Check.Refactor.Nesting  # ADR-0009 the import mirrors the supplier's format
  lib/shop/telemetry.ex: no_warn_undefined  # ADR-0011 OpenTelemetry is an optional dependency
  ```
  The test fails on an exemption the list does not hold, on a line no exemption matches any more (stale: delete it), on a
  Credo comment that names no check, and on a line without an ADR. Never set a check to `false` in `.credo.exs`, never
  add a path to `files: %{excluded: ...}`, never drop `--strict`.
- **A failing test.** `@tag skip: "<the reason and the question for the person>"` on that one test; the run reports it
  as skipped. Never `ExUnit.start(exclude: ...)` in `test_helper.exs`, `--exclude` in the CI command, or a renamed file.
  Mix does not cache test results; do not run CI with `mix test --stale`, which skips the meta-checks when only `docs/`
  changed.

## The architecture rule

`elixir/architecture_test.exs` makes "files under path P (or in module M) must not use X" a failing test with the ADR in
the message. It uses the standard library only and runs with the other tests (`mix test`).

1. Copy `elixir/architecture_test.exs` to `test/architecture_test.exs` of the application (in an umbrella, any one app's
   `test/`). It reads every `.ex` and `.exs` file under the repository root, tests and `config/` included, skipping
   `deps`, `_build`, `node_modules` and hidden folders. The root is `ARCHITECTURE_REPOSITORY_ROOT` when set, else the
   nearest folder above the test holding `.git`.
2. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:lib/shop/domain/ -> Shop.Repo        # ADR-0002 the domain knows nothing of how it is stored
   forbid path:lib/shop/domain/ -> Ecto.Query       # ADR-0002 the domain knows nothing of how it is stored
   forbid mod:ShopWeb -> System.cmd                 # ADR-0005 the web layer never starts processes
   forbid path:lib/ -> DateTime.utc_now             # ADR-0007 time comes from the Clock
   ```
   `path:` matches files by their path from the repository root (`apps/shop/lib/shop/domain/` in an umbrella), `mod:` by
   the module the code sits in (the innermost `defmodule`, nested ones included). The right-hand side is a module
   (`Shop.Repo`, `:os` for an Erlang module) or a function of one (`DateTime.utc_now`, `:os.cmd`) and covers what is under
   it. A use is a remote call or capture (`Repo.all(q)`, `&Repo.all/1`, a type in a `@spec`), a struct (`%Repo{}`), a
   module named as a value, and the `alias`, `import`, `require` or `use` that names it. Aliases (`as:` and
   `alias A.{B, C}` too), `__MODULE__` and nested module names are expanded first. A breach is reported as the longest
   name used, with its line: `ARCH001 lib/shop/domain/order.ex:12 must not use Shop.Repo.all (ADR-0002 ...)`. A line that
   cannot be read, or names no ADR, is `ARCH003`.
3. Run `mix test test/architecture_test.exs`. Today's breaches fail. Turn them into the baseline in one line, then run
   again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     mix test test/architecture_test.exs 2>&1 | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one name: it covers that name, what is under it and the alias or import that leads to
   it, in that file. Another function used in that file still fails, and so does the same function in another file. An
   exception that matches nothing any more is `ARCH002`, so the list can only shrink; an exception for a rule's whole
   target is `ARCH003`.
4. Prove it bites: add a file under a forbidden path that uses a forbidden name (fails with `ARCH001` and the ADR),
   delete it (green); add a line to the exceptions for a file and name that are not used (`ARCH002`), delete it (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `test/architecture_test.exs`; exceptions: <count>``.

It reads source, not compiled code: a function reached through `import` is seen at the `import` line, a module held in a
variable or attribute and called through it (`@repo.all()`) is seen where it is named, and code a macro injects is seen as
the `use` line. Forbid the module that hands a value out as well, or make the layer its own application without the
dependency, which the compiler checks.

## The ADR meta-check

`elixir/adrs_are_enforced_test.exs` goes to `test/adrs_are_enforced_test.exs` (set `@adr_folder` at its top; it needs no
dependencies). It reads every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`,
`**Status**: Accepted`, a `## Status` heading with the value on the next line, a table row `| **Status** | Accepted |`,
`status:` in front matter); an ADR whose status cannot be read fails. For an accepted ADR it takes the lines under its
"## Enforced by", or, for an adopted ADR kept in its own format, under `## <its file name>` in the register
`enforced-by.md` in the ADR folder, and fails when there is no line, a line has an unknown kind, a line names a file that
does not exist (the first path in backticks; `path:line` and `path#Name` are read as `path`), or a `review-only` line
gives no reason. `README.md`, `template*` and the register are not ADRs. Proposed and superseded ADRs are not checked. The
root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder above the test holding `.git`. Prove it bites: set one
accepted ADR's only enforcement line to a file that does not exist, run `mix test test/adrs_are_enforced_test.exs`
(fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | ExUnit, built in; `describe` per function or situation, `setup` for the shared Given | Plain code, no library, `async: true` per module, one test runs from the command line, what every Elixir project and model already reads |
| Assertions | ExUnit's `assert`, `refute`, `assert_raise`, `assert_receive` | A failed `assert a == b` prints the code, left and right with a diff; no library needed |
| Test doubles | Hand-written fakes behind a behaviour, chosen by config; Mox (Apache-2.0, maintained by Dashbit) where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). Mox mocks a behaviour only, per test process, so `async: true` stays safe. Avoid libraries that replace a module globally (`:meck`-based mock): they force `async: false` and leak between tests |
| HTTP seam, inbound | `Phoenix.ConnTest` (or `Plug.Test` without Phoenix); `Phoenix.LiveViewTest` for LiveView | Drives the real router, plugs and controllers in process, no port |
| HTTP seam, outbound | `Req.Test` (Apache-2.0) where the code uses Req: a plug stub per test, in process; Bypass (MIT) for other clients | Req.Test needs no server and is async-safe; Bypass starts a real local server per test and fails on an unexpected request |
| Database seam | Ecto's SQL sandbox (`Ecto.Adapters.SQL.Sandbox`) on the real database engine (Postgres in a CI service container or on the machine) | Each test runs in a transaction rolled back at its end, so database tests stay `async: true`; SQLite standing in for Postgres passes queries the real database rejects. On a developer machine, Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright through the front end's own TypeScript, against the app started by `mix phx.server` in the test environment | One browser tool for every language in the repository. Wallaby (MIT) is the Elixir option where there is no Node toolchain; it needs ChromeDriver matched to the browser. For LiveView behaviour without a browser, `Phoenix.LiveViewTest` |

No common pick here carries a commercial-licence trap except Docker Desktop above. Property tests, where wanted:
StreamData (Apache-2.0).

Red-green: `mix test test/shop/orders_test.exs:42` runs the test on that line (`mix test --only example:ORD-1` runs a
scenario by its id, `mix test --failed` reruns the last failures); see it fail on an assertion (not a compile error)
before writing the code.

## Specification by example

Plain ExUnit, no Gherkin runner. The Gherkin runners for ExUnit (Cabbage, last release 2023; WhiteBread, 2019) are not
maintained: where people who do not read Elixir write the scenarios, they write the spec's examples and the scenarios
stay ExUnit. The layout is the standard ADR "how tests are organised"; in Elixir:

| Spec | ExUnit |
|---|---|
| Feature | a folder under the one specs folder `test/specs/`, named after its spec: `test/specs/order_cancellation/` for `docs/specs/order-cancellation.md` (`OrderCancellation` and `order-cancellation` are read the same) |
| Rule | a `describe "rule: an order can be cancelled until it ships"` block |
| Background (the shared Given) | a named setup in the feature's module, `setup :a_paid_unshipped_order`, whose function returns the Given into the test's context; shared by several files, a function in a module under `test/support/` that each `setup` calls |
| Scenario | a `test "a paid, unshipped order that is cancelled is refunded in full", %{order: order}` |
| Scenario outline | a `for` over the rows around one tagged `test` whose name holds the row: one test per row, all carrying the one id |
| Example id | `@tag example: "ORD-1"` on the line above the `test` |

The tag is ExUnit's own: `mix test --only example:ORD-1` runs exactly that scenario, it shows in the failure report, and
it is read from the source without running anything:
```elixir
defmodule Shop.Specs.OrderCancellation.APaidUnshippedOrderTest do
  use ExUnit.Case, async: true
  setup :a_paid_unshipped_order

  @tag example: "ORD-1"
  test "a paid, unshipped order that is cancelled is refunded in full", %{order: order} do
    assert {:ok, %{refunded: 100}} = Shop.cancel(order)
  end

  defp a_paid_unshipped_order(_context), do: %{order: Shop.place_order!(paid: 100)}
end
```

The specs call only the public entry of the system (the context's entry module, or the web layer through
`Phoenix.ConnTest`), never its internals or the repo. In an umbrella, the specs are their own app (`apps/shop_specs`)
whose only `in_umbrella` dependency is the entry app: a call into another app is then a compile error under
`--warnings-as-errors`. In one application, every module is reachable from the tests: add a line to
`architecture-rules.txt` such as `forbid path:test/specs/ -> Shop.Repo  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. A folder `test/specs/` in the application that holds the specs, one folder per feature under it.
2. `elixir/specs/specs_match_their_examples_test.exs` into `test/specs/` (set `@spec_folder`). It reads every `_test.exs`
   file under its own folder as source and fails when an example of an `Agreed` spec has no scenario, a scenario's id is
   in no spec, two scenarios prove one example, a scenario sits in another feature's folder, or a spec with open
   questions is `Agreed` or already has scenarios. The root for the specs is `SPEC_REPOSITORY_ROOT` when set, else the
   nearest folder above it holding `.git`.
3. The same test holds the layout: a test under `test/specs/` without `@tag example:`, with two, or with a value that is
   not an id (`"ord-1"`) fails it, and so does a test file directly in `test/specs/` rather than in a feature folder.
   Only the meta-check's own file is exempt.
4. Prove each bites: a scenario without `@tag example:` (fails naming the file, line and test); one directly in
   `test/specs/` (fails, outside a feature folder); an example added to an agreed spec with no scenario (fails naming the
   example); then remove each.
