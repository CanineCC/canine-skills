# Rust (Cargo)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
build or test fails naming the decision, remove it, green).

### 1. The compiler itself
- **Layers as crates.** A layer that must not know another is its own workspace member without a dependency on it: the
  dependency is missing from its `Cargo.toml`, so a breach does not compile. The strongest and cheapest rule there is.
  Where the code already has the layers as crates, lock the dependencies with `lock-boundaries` so nobody adds one.
- **Visibility.** Modules private by default, `pub(crate)` for what other modules of the crate may use, `pub` only for the
  crate's public entry. A trait others must not implement is sealed (a public trait with a private supertrait).
  `#[non_exhaustive]` on public enums and structs that will grow.
- **The type system.** An ADR about values (an id is never a bare `String`, money is never an `f64`) becomes a newtype
  with a private field and one checked constructor: `pub struct MemberId(String);` with `impl MemberId { pub fn
  parse(s: &str) -> Result<Self, IdError> }` and no `From<String>`. A wrong value then does not compile.
- **Lint levels in `Cargo.toml`.** Rules the compiler already knows, set to fail, for every target:
  ```toml
  [lints.rust]
  unsafe_code = "forbid"
  unfulfilled_lint_expectations = "deny"   # an exemption that no longer applies fails (see "A build red before the setup")
  ```
  In a workspace, write them once under `[workspace.lints.rust]` and put `[lints] workspace = true` in every member.

### 2. A linter rule set to error
- **Banned APIs** ("never `SystemTime::now`, use the clock", "never `std::process::exit` outside `main`"): Clippy's
  `disallowed-methods`, `disallowed-types` and `disallowed-macros` in `clippy.toml` at the workspace root, each with the ADR
  in its reason, and the lint set to `deny`, so `cargo clippy --all-targets` fails on a breach:
  ```toml
  # clippy.toml
  disallowed-methods = [
    { path = "std::time::SystemTime::now", reason = "read time through the Clock (ADR-0005)" },
  ]
  disallowed-types = [
    { path = "std::collections::HashMap", reason = "use IndexMap where order is shown (ADR-0007)" },
  ]
  ```
  ```toml
  # Cargo.toml ([workspace.lints.clippy] in a workspace)
  [lints.clippy]
  disallowed_methods = "deny"
  disallowed_types = "deny"
  disallowed_macros = "deny"
  ```
  These ban an API in the whole crate. A ban for one folder or module only is the architecture test (rung 3).
- **Built-in Clippy rules** (`unwrap_used`, `expect_used`, `print_stdout`, `dbg_macro`, `await_holding_lock`): set each one
  the ADR needs to `deny` under `[lints.clippy]`. Run `cargo clippy --all-targets` in CI without `-D warnings` on an
  existing code base: `-D warnings` turns every older warning red as well. Add it only when the code has none.

### 3. An architecture test
- **"This part must not use that"** inside one crate, by folder or module (a domain module that must not know storage, a
  handler that must not start processes): no mainstream tool does this for Rust. Use the `architecture.rs` template in
  `rust/` next to this file. See "The architecture rule" below.
- **Conventions over a whole layer** (every handler is in `handlers/`, every public type in `api/` is
  `#[non_exhaustive]`): an integration test that parses the files with `syn` and asserts the convention, named after the
  decision. Dependency rules between crates go through `lock-boundaries` (`cargo tree -e normal` shows them).

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it, named
after the decision.

## A build red before the setup

Exempt the named item, never the class:
- A vulnerable or unmaintained crate with no fixed release (cargo-deny, installed with `cargo install --locked
  cargo-deny`; `cargo deny init` writes `deny.toml`): ignore that one advisory by its id under `[advisories]`, with the reason:
  ```toml
  [advisories]
  ignore = [
    { id = "RUSTSEC-2024-0436", reason = "paste is unmaintained, pulled in by <crate>; no replacement yet; check again at the next upgrade" },
  ]
  ```
  Run it as `cargo deny check -D advisory-not-detected advisories`: an ignore whose advisory no longer matches any crate
  is then an error, not a warning, so the list only shrinks (without `-D` it only warns and passes). Never drop
  `advisories` from the `cargo deny check` command, never `unmaintained = "none"` or `yanked = "allow"`: that lets every
  future advisory through. With `cargo audit`, the same is `ignore = ["RUSTSEC-…"]` in `.cargo/audit.toml`, one id per line.
- A compiler or Clippy lint in one place: `#[expect(clippy::disallowed_methods, reason = "<why, ADR-n>")]` on that one item.
  With `unfulfilled_lint_expectations = "deny"` the build fails once the item no longer needs it, so the list only
  shrinks. Never `#![allow(...)]` at the crate root, a lint set to `"allow"` in `[lints]`, `-A` in the command, `--cap-lints`
  or `RUSTFLAGS`.
- A failing test: `#[ignore = "<reason and the question for the person>"]` on that one test, never `--skip` in CI or a
  filtered test target.

## The architecture rule

`rust/architecture.rs` makes "files under path P (or in module M) must not use X" a failing test with the ADR in the
message. It runs with the other tests (`cargo test`).

1. Copy `rust/architecture.rs` to `tests/architecture.rs` of one package. In a workspace, any one package (the one that
   holds the application, or a member `architecture` with `publish = false`): it checks every `.rs` file under the
   repository root, skipping `target` and hidden folders.
2. Add its dev-dependencies to that package:
   ```
   cargo add --dev syn@3 --features full,visit
   cargo add --dev proc-macro2@1 --features span-locations
   ```
3. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:src/domain/ -> crate::store       # ADR-0002 the domain knows nothing of how it is stored
   forbid path:src/domain/ -> sqlx               # ADR-0002 the domain knows nothing of how it is stored
   forbid mod:crate::handlers -> std::process    # ADR-0005 handlers never start processes
   ```
   `path:` matches files by their path from the repository root (`crates/app/src/domain/` in a workspace), `mod:` by the
   module the code sits in, inline modules included. The right-hand side is a path from a crate name (`std::process`,
   `sqlx`) or from `crate`. A use is any path in the code under it: a `use` item, a type, an expression, a pattern, a
   macro's arguments. `crate::`, `self::`, `super::` and names brought in by `use` (renamed ones too) are expanded first.
   A breach is reported as the longest path used (`std::fs::read`, not the `use std::fs;` before it) with its line:
   `ARCH001 src/domain/order.rs:12 must not use std::fs::read (ADR-0002 …)`. A line that cannot be read, or names no ADR,
   is `ARCH003`.
4. Run `cargo test --test architecture`. Today's breaches fail. Turn them into the baseline in one line, then run again
   (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     cargo test --test architecture 2>&1 | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one item: it covers that item, its members and the `use` that brings it in, in that file.
   Another item used in that file still fails, and so does the same item in another file. An exception that matches
   nothing any more is `ARCH002`, so the list can only shrink; an exception for a rule's whole target is `ARCH003`.
5. Prove it bites: add a file under a forbidden path that uses a forbidden item (fails with `ARCH001` and the ADR),
   delete it (green); add a line to the exceptions for a file and item that are not used (`ARCH002`), delete it (green).
6. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `tests/architecture.rs`; exceptions: <count>``.

It reads code, not types: a value of a forbidden type reached without naming it (returned by another module's function)
and items behind a glob import are not seen (the glob `use` itself is). Forbid the module that hands the value out too,
or make the layer its own crate without the dependency, which the compiler checks.

## The ADR meta-check

`rust/adrs_are_enforced.rs` goes to `tests/adrs_are_enforced.rs` of one package (set `ADR_FOLDER` at its top; it needs no
dependencies). It reads every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, a `## Status`
heading with the value on the next line, a `| **Status** | Accepted |` table row, `status:` in front matter) and fails on an ADR whose status cannot be read. For
an accepted one it takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format, under
`## <its file name>` in the register `docs/adr/enforced-by.md`, and fails when there is no line, a line has an unknown kind,
a line names a file that does not exist (`path:line` and `path#Name` are read as `path`), or a `review-only` line gives no
reason. Proposed and superseded ADRs are not checked; `README.md`, `template*` and the register are not ADRs. The root is
`ADR_REPOSITORY_ROOT` when set, else the nearest folder with `.git` above the package. Prove it bites: set one accepted
ADR's only enforcement line to a file that does not exist, run `cargo test --test adrs_are_enforced` (fails naming the
ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | The built-in harness (`#[test]`, `cargo test`); `rstest` for fixtures and parameterised cases | Plain functions, no runner to install, one test runs from the command line, every Rust developer and model knows it. rstest: MIT or Apache-2.0, maintained |
| Assertions | `assert!`, `assert_eq!`, `assert!(matches!(…))`; `pretty_assertions` for large values | Failure shows left and right; pretty_assertions adds a diff (MIT or Apache-2.0). Give `assert!` a message naming what was expected |
| Test doubles | Hand-written fakes behind a trait; `mockall` where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). A trait the code owns plus a fake struct is plain code a model reads at a glance. mockall: MIT or Apache-2.0 |
| HTTP seam | The server's router driven in process (axum: `tower::ServiceExt::oneshot`; actix-web: `actix_web::test`); `wiremock` for HTTP the code calls out to | The real routing, extractors and middleware without a port. wiremock starts a real local server per test (MIT or Apache-2.0) |
| Database seam | `testcontainers` with `testcontainers-modules` and the real database engine; `#[sqlx::test]` where the code uses sqlx | An in-memory stand-in (SQLite for Postgres) passes queries the real database rejects. Both MIT or Apache-2.0 |
| Browser | Playwright in the front end's own TypeScript | There is no maintained official Playwright for Rust; one browser tool for every language in the repository |

No paid licence among these. Run `cargo deny check licenses` with an `allow` list so a copyleft crate arriving through a
dependency fails the build instead of shipping.

Red-green: `cargo test <test_name>` runs the tests whose path contains the name (add `--test <target>` or `-p <package>`
to narrow it, `-- --exact` for the full path); see it fail on an assertion (not a compile error) before writing the code.

## Specification by example

Plain tests, no Gherkin runner, unless people who do not read Rust write the scenarios (then `cucumber`, MIT or
Apache-2.0). The layout is the standard ADR "how tests are organised"; in Rust:

| Spec | Rust |
|---|---|
| Feature | a module folder in the one specs target, named after its spec in snake case (`order_cancellation/` for `docs/specs/order-cancellation.md`) |
| Rule | an optional sub-module |
| Background (the shared Given) | a function (or a struct with a constructor) in the feature's `mod.rs` that each scenario calls first; or an rstest `#[fixture]` |
| Scenario | a `#[test] fn` |
| Scenario outline | `#[rstest]` with `#[case(…)]` lines |
| Example id | the test's name starts with the id in snake case: `fn ord_1_when_cancelled_it_is_refunded_in_full()` proves ORD-1 |

The id is a name prefix, not an attribute: Rust has no custom attribute without writing a procedural macro crate, while a
prefix needs no code, shows in every test report, and `cargo test --test specs ord_1_` runs exactly that scenario.

The specs see only the public entry of the system (its API or application crate), never its internals or the database. In
a workspace the specs are their own member (`<product>-specs`, `publish = false`) whose only dependency on the system is
that crate: a missing dependency makes a breach a compile error, and only `pub` items are visible. In a single-package
repository the specs are the integration test target `tests/specs/`, which sees only `pub` items (a binary through
`env!("CARGO_BIN_EXE_<name>")`) but shares the package's dependencies: add a line to `architecture-rules.txt` such as
`forbid path:tests/specs/ -> sqlx  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. The specs target: `tests/specs/main.rs` in the specs package (Cargo builds it as the test target `specs`). Copy
   `rust/specs/main.rs` there and declare each feature module in it.
2. Copy `rust/specs/specs_match_their_examples.rs` next to it (declared in `main.rs` as `mod specs_match_their_examples;`),
   set `SPEC_FOLDER` (from the repository root) and `SCENARIO_ROOT` (from the package folder), and add
   `cargo add --dev syn@3 --features full`. It follows the module declarations from `main.rs` and fails when an example of
   an `Agreed` spec has no scenario, a scenario's id is in no spec, two scenarios prove one example, a scenario sits in
   another feature's folder, or a spec with open questions is `Agreed` or already has scenarios.
3. The same file holds the layout rules: a test in the specs target without an example id fails, and so does a test
   outside a feature module. Only the module `specs_match_their_examples` is exempt.
4. Prove each bites: a scenario without an id; one in `main.rs` itself; an example added to an agreed spec with no
   scenario (`cargo test --test specs` fails naming each); then remove each.
