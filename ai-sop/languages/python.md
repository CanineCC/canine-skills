# Python (CPython, pip and uv)

Version: 1
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the check fails naming the decision, remove it, green). Install every tool as a dev dependency with the repository's own
package manager (`uv add --dev mypy ruff import-linter pytest`, or the Poetry, PDM or pip-tools equivalent), never into
the system Python, and run each from CI and from the test run.

### 1. The type checker in strict mode
Python has no compiler that refuses a breach, so the type checker is the first rung: mypy with `strict = true`. It runs
from the project's own environment (no Node runtime), is the reference implementation of the typing rules, and its strict
set includes `warn_unused_ignores`, so a per-line exemption that no longer matches fails. Where the repository already
runs pyright, basedpyright, ty or pyrefly in strict mode, keep that one instead of adding a second checker.
```toml
[tool.mypy]
strict = true
enable_error_code = ["ignore-without-code", "redundant-expr", "truthy-bool"]
```
- **The type system.** An ADR about values (an id is never a bare `str`, money is never a `float`) becomes a type:
  `MemberId = NewType("MemberId", str)`, a frozen `@dataclass(frozen=True, slots=True) class Money`. Passing a bare
  string where a `MemberId` is wanted is then an `arg-type` error.
- **Visibility.** Python cannot hide a module, so the public entry is a convention the next rungs enforce: names that
  are not part of a package's entry start with `_`, the entry lists them in `__all__`, and other packages import only the
  entry (rung 2, import-linter).
- **Closed sets and constants.** `Literal[...]` or an `Enum` for a closed set (with `assert_never` in the last branch, so
  a new member is an error where it is not handled), `Final` for a constant, `@final` on a class that must not be
  subclassed.
- **An existing codebase.** Turn strict on for the whole project and relax named modules only, listed by name in an
  override, never a wildcard over the whole package; record them as the ADR's exceptions and remove a module when it is
  typed:
  ```toml
  [[tool.mypy.overrides]]
  module = ["app.legacy.importer", "app.legacy.report"]   # ADR-0005 exceptions: not yet typed
  disallow_untyped_defs = false
  disallow_incomplete_defs = false
  ```

### 2. A linter rule (every selected rule fails the run)
Ruff has no severity levels: every selected rule is an error and `ruff check` exits non-zero. Select the rules the ADRs
need and nothing that is then ignored.
- **Banned APIs** ("never `datetime.now()`, use the clock", "never `requests`, use the HTTP client"): ruff's
  `flake8-tidy-imports.banned-api` (rule `TID251`). It fails on the import and on any use of the banned name, including
  `datetime.datetime.now()` through an alias. Put the ADR in the message:
  ```toml
  [tool.ruff.lint]
  extend-select = ["TID251", "RUF100"]

  [tool.ruff.lint.flake8-tidy-imports.banned-api]
  "datetime.datetime.now".msg = "ADR-0007 time comes from the Clock port"
  "requests".msg = "ADR-0008 outbound HTTP goes through httpx and the client wrapper"
  ```
  `RUF100` makes a `# noqa` that no longer matches anything fail, so exemptions only shrink.
- **A ban for one folder only** (a part of a package, such as `sqlalchemy.orm`, which import-linter cannot name): a
  `ruff.toml` in that folder with `extend = "../../pyproject.toml"` (the path to the root config) and its own
  `[lint.flake8-tidy-imports.banned-api]` table. That table replaces the root's for the folder, so repeat the root's
  bans in it.
- **"This part must not import that"** (models that must not know persistence, a layer that must not reach an outer
  one, a package that must not import an optional dependency): import-linter. See "The architecture rule" below.
- **Other built-in rules** the ADRs need (`B` bugbear, `S` bandit security, `ASYNC`, `PLC0415` imports at the top, `DTZ`
  timezone-aware datetimes): add their codes to `extend-select`.

### 3. An architecture test
For rules over a whole layer that are not about imports (every handler class lives in `handlers`, every command has a
handler, every endpoint declares its permission): a plain pytest test that imports the package, walks it with
`pkgutil.walk_packages` and `inspect`, and asserts the rule, with the ADR in the test's name and failure message. Import
rules between packages belong to import-linter, not to such a test.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable package with no fixed release** (pip-audit, or the repository's own audit step): ignore that advisory by
  its id, `pip-audit --ignore-vuln GHSA-xxxx-xxxx-xxxx`, with a comment next to it naming the package and why. Never remove
  the audit step or let it pass with a non-zero result allowed: that lets every future vulnerable package through.
- **A ruff finding in one place:** `# noqa: <CODE>  <reason>` on that line. Never add the code to `ignore` or
  `extend-ignore`, never a `per-file-ignores` glob, never `--exit-zero`. With `RUF100` selected, a stale `noqa` fails.
- **A type error in one place:** `# type: ignore[<code>]  <reason>` on that line. Never `ignore_errors = true` on a
  module, never drop `strict`, never a bare `# type: ignore` (`ignore-without-code` fails it). Strict mode fails a stale
  ignore.
- **A failing test:** mark that one test `@pytest.mark.xfail(strict=True, reason="<the question for the person>")`; it
  fails again the day the test passes, so the mark cannot be forgotten. Never `--deselect`, `--ignore`, `-k "not ..."`
  in the configuration or the CI command.
- **A warning turned into an error** (`filterwarnings = ["error"]`): ignore that one message on that one test with
  `@pytest.mark.filterwarnings("ignore:<message>:<Category>")`, never a global `ignore::DeprecationWarning`.
- **An import-linter breach:** one `ignore_imports` line per module and import, never a wildcard (`app.models.* -> ...`).

## The architecture rule

import-linter (BSD-2-Clause) is the equivalent of the C# architecture analyzer and does all of it with its own config:
the rules are contracts, each named after its ADR; today's breaches are the contract's `ignore_imports`, one line per
module and import; a new breach fails naming the contract; and an ignore that matches no import any more fails the run
(`No matches for ignored import ...`, the default `unmatched_ignore_imports_alerting = "error"`), so the list can only
shrink. `languages/python/test_architecture.py` runs it inside the test run, so a breach also fails `pytest`.

1. Add `import-linter` to the dev dependencies. The package must be importable in that environment (installed, editable
   or not, or on `PYTHONPATH` for a `src/` layout that is not installed).
2. Write one `forbidden` contract per rule in `pyproject.toml` (or `.importlinter`), the ADR at the start of its name:
   ```toml
   [tool.importlinter]
   root_packages = ["app"]
   include_external_packages = true          # needed to forbid a third-party or standard-library package

   [[tool.importlinter.contracts]]
   id = "adr-0004"
   name = "ADR-0004 models know nothing about how they are stored"
   type = "forbidden"
   source_modules = ["app.models"]
   forbidden_modules = ["app.store", "sqlalchemy", "sqlite3"]
   allow_indirect_imports = true             # a direct import is the breach; chains are the layers contract's job
   ignore_imports = [
   ]
   ```
   `source_modules` covers the package and everything under it. An external package is forbidden whole (`sqlalchemy`,
   not `sqlalchemy.orm`); for part of one, use a folder-scoped ruff ban (rung 2). Dependency direction between layers
   is a `layers` contract, independence between features an `independence` contract, with the same ADR naming and
   `ignore_imports` rules (see `lock-boundaries`).
3. Run `lint-imports`. Today's breaches fail. Turn them into the baseline, contract by contract, then run again (green):
   ```
   lint-imports --no-cache --contract adr-0004 | grep -oE '^-   [^ ]+ -> [^ ]+' \
     | sed -E 's/^-   (.*)$/    "\1",/' | sort -u
   ```
   Paste the lines into that contract's `ignore_imports`, under a comment: `# Known breaches when the rule was written.
   Remove a line when its import is gone; never add one.` An exception is one module and one import: a new import in that
   module still fails, and so does the same import in another module.
4. Copy `languages/python/test_architecture.py` into the test folder (set `CONFIG` if the contracts are not in
   `pyproject.toml`). Keep `lint-imports` in CI and pre-commit as well where the repository has them.
5. Prove it bites: add a module under the source package that imports the forbidden one (fails, naming the ADR and
   `module -> import`), delete it (green); add an ignore line for an import that does not exist (fails, `No matches for
   ignored import`), delete it (green).
6. Record in the ADR: ``- `analyzer`: `pyproject.toml#adr-0004` import-linter contract adr-0004; exceptions: <count>``.

import-linter reads `import` statements, including those inside functions and under `TYPE_CHECKING`. It cannot see
`importlib.import_module("...")` or `__import__`: where a rule must hold against those, ban them with `TID251` in that
folder.

## The ADR meta-check

`languages/python/test_adrs_are_enforced.py` goes into the existing test folder (set `ADR_FOLDER` at its top). It reads
every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`, a `## Status`
heading with the value on the next line, a table row `| **Status** | Accepted |`, `status:` in front matter); an ADR
whose status cannot be read fails. For an accepted ADR it takes the lines under its "## Enforced by", or, for an adopted
ADR kept in its own format, under `## <its file name>` in the register `enforced-by.md` in the ADR folder, and fails
when there is no line, a line has an unknown kind, a line names a file that does not exist (`path:line` and `path#Name`
are read as `path`), or a `review-only` line gives no reason. `README.md`, `template*` and the register are not ADRs.
Proposed and superseded ADRs are not checked. The root is `ADR_REPOSITORY_ROOT` when set, else the nearest folder above
the test holding `.git`. Prove it bites: set one accepted ADR's only enforcement line to a file that does not exist, run
`pytest tests/test_adrs_are_enforced.py` (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | pytest (MIT) | Plain functions and classes, a new class instance per test, fixtures instead of inheritance, one test runs from the command line, the standard in current Python code |
| Assertions | Plain `assert`, `pytest.raises(match=...)`, `pytest.approx` | pytest rewrites `assert` to show both sides and the difference; no library to learn |
| Test doubles | Hand-written fakes and pytest fixtures; `monkeypatch` for the environment; `unittest.mock.create_autospec` where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). `autospec` makes a call with the wrong signature fail instead of passing silently |
| HTTP seam, inbound | The web framework's in-process test client: Starlette, FastAPI and Litestar `TestClient`, `httpx.ASGITransport`, Django's `Client`, Flask's `test_client()` | Drives the real routing, validation and middleware without a server or a port |
| HTTP seam, outbound | respx (BSD-3-Clause) for httpx; responses (Apache-2.0) for requests | Fails on an unexpected request, and lets the test assert what was sent |
| Database seam | testcontainers-python (Apache-2.0) with the real database engine | SQLite standing in for PostgreSQL or MySQL passes queries the real database rejects. On a developer machine, Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright for Python with pytest-playwright (Apache-2.0), or the front end's own Playwright in TypeScript when the UI is a separate front end | One browser tool for every language in the repository |

No common pick here carries a commercial-licence trap except Docker Desktop above; check any GPL or AGPL test dependency
before it ships inside a distributed product.

Red-green: `pytest tests/test_orders.py::TestAPaidOrder::test_when_cancelled_it_is_refunded` runs one test (prefix
`uv run` in a uv project); see it fail on an assertion (not an import or syntax error) before writing the code.

## Specification by example

Plain pytest, no Gherkin runner, unless people who do not read Python write the scenarios (then pytest-bdd, MIT). The
layout is the standard ADR "how tests are organised"; in Python:

| Spec | pytest |
|---|---|
| Feature | a folder (package) in the one specs package, `tests/specs/order_cancellation/` for `docs/specs/order-cancellation.md` |
| Rule | an optional sub-folder |
| Background (the shared Given) | a class named as the situation, `class TestAPaidUnshippedOrder:`, whose `setup_method` sets up the Given (pytest makes a new instance per test); or a fixture in the feature's `conftest.py` when several classes share it |
| Scenario | a method or function named as what happens, `test_when_cancelled_it_is_refunded_in_full` |
| Scenario outline | `@pytest.mark.parametrize` on the scenario |
| Example id | `@pytest.mark.example("ORD-1")` on the scenario |

The example id is a registered marker rather than a name prefix: it keeps test names as sentences, and with
`--strict-markers` a misspelt marker fails collection. The specs meta-check reads the marker from the source.

The specs package imports only the public entry of the system (its API, its application layer or the package's
`__init__`), never its internals or the database.

Setting it up:
1. A specs package `tests/specs/` with an `__init__.py`, and one per feature folder (or `--import-mode=importlib`), so
   test files with the same name in two features do not clash.
2. Register the marker in the pytest configuration and make unknown markers fail:
   ```toml
   [tool.pytest.ini_options]
   addopts = "--strict-markers"
   markers = ["example(id): the id of the spec example this scenario proves"]
   ```
3. `languages/python/specs/test_specs_match_their_examples.py` into `tests/specs/` (set `SPEC_FOLDER`). It fails when an
   example of an `Agreed` spec has no scenario, a scenario's id is in no spec, two scenarios prove one example, a scenario
   sits in another feature's folder, or a spec with open questions is `Agreed` or already has scenarios. It also holds the
   layout: a test in the specs package without `@pytest.mark.example`, or a scenario directly in `tests/specs/` rather than
   in a feature folder, fails it. Only this file itself is exempt. The root is `SPEC_REPOSITORY_ROOT` when set, else the
   nearest folder above it holding `.git`.
4. The public entry only: an import-linter contract (see "The architecture rule") with `source_modules = ["tests.specs"]`
   and the internal packages as `forbidden_modules` (add `"tests"` to `root_packages`; `tests` must be a package), named
   after the test-layout ADR.
5. Prove each bites: a scenario without `@pytest.mark.example` (the meta-check fails naming the test); one directly in
   `tests/specs/` (fails, outside a feature folder); an example added to an agreed spec with no scenario (fails naming the
   example); then remove each.
