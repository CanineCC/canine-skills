# Go (the go command and modules)

Version: 2
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the build or the test run fails naming the decision, remove it, green). Go has no compiler warnings: an unused import or
variable is already an error, so nothing here is "a warning set to error".

### 1. The compiler itself
- **`internal/` directories.** A package under `a/b/internal/` can be imported only by code under `a/b/`. Put a part's
  internals under its own `internal/` (`billing/internal/ledger`) and every other part gets a compile error
  (`use of internal package ... not allowed`) when it reaches in. The strongest and cheapest rule Go has. Where the code
  already has this shape, lock it with `lock-boundaries` so nobody moves a package out of `internal/`.
- **Visibility.** A lower-case identifier is invisible outside its package. Export only the package's entry; keep
  helpers, fields and constructors' internals unexported.
- **The type system.** An ADR about values (an id is never a bare `string`, money is never a `float64`) becomes a type.
  A defined type `type MemberID string` still accepts an untyped constant (`Find("m-1")`) and a conversion
  (`MemberID(s)`), so for a value that must not be forged use a struct with an unexported field and one constructor:
  ```go
  // ID is a member id; only Parse makes one (ADR-0003 an id is never a bare string).
  type ID struct{ value string }

  func Parse(s string) (ID, error) { /* validate */ return ID{value: s}, nil }
  ```
  Passing a `string` where an `ID` is wanted is then `cannot use name (variable of type string) as members.ID value`.
- **Ports.** Declare the interface in the package that uses it, and pin each adapter to it at compile time:
  `var _ ports.OrderStore = (*Store)(nil)`.
- **`go vet ./...`** in CI and before each commit. `go test` runs a high-confidence part of vet by itself; the rest only
  runs when asked.

### 2. A linter rule set to fail
golangci-lint v2 runs the linters below and exits non-zero on any finding. Install a pinned release binary (the
project's own install script or release archive, not `go install`) in CI and on the machine. The tool is GPL-3.0: running
it is free for commercial use, it is not linked into the product. Configure `.golangci.yml` at the module root:
```yaml
version: "2"
linters:
  default: none            # an existing repository: add linters one at a time, each with its red start handled
  enable: [depguard, forbidigo, nolintlint]
  settings:
    forbidigo:
      analyze-types: true  # matches time.Now through an import alias too
      forbid:
        - pattern: ^time\.Now$
          msg: ADR-0007 time comes from the Clock port
    depguard:
      rules:
        everywhere:
          deny:
            - pkg: io/ioutil
              desc: ADR-0006 io/ioutil is replaced by io and os
    nolintlint:
      require-explanation: true
      require-specific: true
      allow-unused: false  # a //nolint that suppresses nothing any more fails, so exemptions only shrink
issues:
  max-issues-per-linter: 0 # report every finding; the defaults (50 and 3) hide the rest
  max-same-issues: 0
```
- **Banned APIs** ("never `time.Now`, use the clock", "never `http.DefaultClient`"): forbidigo, one `pattern` per API, the
  ADR in `msg`.
- **A package banned everywhere** ("never `github.com/pkg/errors`", "never `math/rand`"): depguard, the ADR in `desc`.
  depguard matches by prefix: write `math/rand$` to ban that package and not `math/rand/v2`.
- **"This part must not import that"** (a layer that must not know persistence, a feature that must not reach into
  another): the architecture rule below, which has a shrink-only exceptions list. Do not express it a second time in
  depguard.
- **Other linters the ADRs need**: `errcheck` (no ignored errors), `exhaustive` (every case of a closed set handled in a
  `switch`), `staticcheck`, `bodyclose`, `contextcheck`: add them to `enable` with their settings.

### 3. An architecture test
For rules over a whole layer that are not about imports (every handler implements `Handler`, every command has a
handler, every exported function of a package takes a `context.Context` first): a plain Go test that reads the code with
`go/parser` (syntax) or `golang.org/x/tools/go/packages` (types), with the ADR in the test's name and failure message.
Import rules between packages belong to the architecture rule below.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it,
named after the decision.

## A build red before the setup

Exempt the named item, never the class of problem:
- **A vulnerable module with no fixed release.** The gate is govulncheck (BSD-3-Clause, the Go project's own), which
  reports only advisories the code can reach. It has no option to exempt one advisory, so run it as JSON and except that
  one id by name, failing on every other and on the exemption once it is no longer reached:
  ```sh
  govulncheck -format json ./... > govulncheck.json
  reached=$(jq -r 'select(.finding.trace[0].function) | .finding.osv' govulncheck.json | sort -u)
  exempt='GO-2026-4762'   # google.golang.org/grpc: <why it cannot be upgraded yet>; remove when a fixed release can be taken
  left=$(grep -vxF -e "$exempt" <<<"$reached" || true)
  [ -z "$left" ] || { echo "reachable advisories:"; echo "$left"; exit 1; }
  grep -qxF -e "$exempt" <<<"$reached" || { echo "$exempt is no longer reached: remove its exemption"; exit 1; }
  ```
  Where a fixed release exists, take it (`go get <module>@<fixed version>`, `go mod tidy`) instead. Never drop the
  govulncheck step, run it with `|| true`, or switch it to `-scan module` to make it pass.
- **A linter finding in one place:** `//nolint:<linter> // <reason>` on that line. Never a `linters.exclusions.rules`
  entry for a path or a text, never removing the linter from `enable`, never `--new-from-rev`, `--new-from-patch` or
  `issues.new: true` (each hides every finding already in the code). With nolintlint as above, a `//nolint` without a
  linter or a reason fails, and so does one that no longer suppresses anything.
- **A vet finding:** vet has no per-line exemption; fix the line. Never `go test -vet=off`.
- **A failing test:** `t.Skip("<the question for the person>")` as the first line of that one test. Never `-skip` or a
  `-run` filter in the CI command, never a build tag or a renamed file to drop a test.

## The architecture rule

`go/architecture/architecture_test.go` makes "files under path P (or in package P) must not use X" a failing test with
the ADR in the message. It uses the standard library only and runs with the other tests (`go test ./...`).

1. Copy `go/architecture/architecture_test.go` to `architecture/` in the module at the repository root (a folder with
   only test files is a valid package). It checks every `.go` file under the repository root, test files included,
   skipping `vendor`, `testdata`, folders starting with `.` or `_`, and generated files (a
   `// Code generated ... DO NOT EDIT.` line). The root is `ARCHITECTURE_REPOSITORY_ROOT` when set, else the nearest
   folder above the test holding `.git`.
2. Write the rules in `architecture-rules.txt` at the repository root, one per line, each naming its ADR:
   ```
   forbid path:internal/domain/ -> example.com/shop/internal/store      # ADR-0002 the domain knows nothing of how it is stored
   forbid path:internal/domain/ -> database/sql                         # ADR-0002 the domain knows nothing of how it is stored
   forbid pkg:example.com/shop/internal/handlers -> os/exec             # ADR-0005 handlers never start processes
   ```
   `path:` matches files by their path from the repository root (`services/api/internal/domain/` in a repository with
   several modules), `pkg:` by the import path of the file's package, from the `module` line of its nearest `go.mod`.
   Both cover everything under them. The right-hand side is an import path and covers the packages under it
   (`go.mongodb.org/mongo-driver` covers `.../mongo-driver/bson`). In Go a package is used only through an import, so a
   use is an import declaration, blank (`_`) and dot imports included. A breach names file and line:
   `ARCH001 internal/domain/order.go:7 must not use database/sql (ADR-0002 ...)`. A line that cannot be read, or names
   no ADR, is `ARCH003`.
3. Run `go test ./architecture`. Today's breaches fail. Turn them into the baseline in one line, then run again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     go test -count=1 ./architecture -run TestEveryFileKeepsTheArchitectureDecisions 2>&1 \
       | grep -oE 'ARCH001 [^ ]+ must not use [^ ]+' \
       | sed -E 's/ARCH001 ([^ :]+):[0-9]+ must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one imported package: another package imported by that file still fails, and so does
   the same package in another file. An exception that matches nothing any more is `ARCH002`, so the list can only
   shrink.
4. Prove it bites: add a file under a forbidden path that imports a forbidden package (fails with `ARCH001` and the
   ADR), delete it (green); add a line to the exceptions for a file and package that are not imported (`ARCH002`),
   delete it (green).
5. Record in the ADR: ``- `architecture-test`: `architecture-rules.txt:<n>` checked by `architecture/architecture_test.go`; exceptions: <count>``.

It reads imports, not types: a value of a forbidden package's type handed over by another package is not seen. Forbid
the package that hands it out too, or move the forbidden package under an `internal/` the part cannot reach, which the
compiler checks.

## The ADR meta-check

`go/architecture/adrs_are_enforced_test.go` goes next to the architecture rule (`architecture/`; set `adrFolder` at its
top). It reads every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, `**Status**: Accepted`,
a `## Status` heading with the value on the next line, a table row `| **Status** | Accepted |`, `status:` in front
matter); an ADR whose status cannot be read fails. For an accepted ADR it takes the lines under its "## Enforced by", or,
for an adopted ADR kept in its own format, under `## <its file name>` in the register `enforced-by.md` in the ADR folder,
and fails when there is no line, a line has an unknown kind, a line names a file that does not exist (the first path in
backticks; `path:line` and `path#Name` are read as `path`), or a `review-only` line gives no reason. `README.md`,
`template*` and the register are not ADRs. Proposed and superseded ADRs are not checked. The root is
`ADR_REPOSITORY_ROOT` when set, else the nearest folder above the test holding `.git`. Prove it bites: set one accepted
ADR's only enforcement line to a file that does not exist, run
`go test ./architecture -run TestEveryAcceptedDecisionNamesAnEnforcementThatExists` (fails naming the ADR), put it back
(green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | The standard `testing` package, table tests with `t.Run` per row | Plain functions, no library, one test runs from the command line, what every Go repository and tool already reads |
| Assertions | Plain `if got != want { t.Errorf("Total() = %v, want %v", got, want) }`; go-cmp (BSD-3-Clause) `cmp.Diff(want, got)` for structs and slices | The message says what was called, what came and what was wanted; `cmp.Diff` shows only the fields that differ. Use testify (MIT) only where the repository already has it |
| Test doubles | Hand-written fakes behind small interfaces declared by the consumer; go.uber.org/mock (Apache-2.0) where a generated mock is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). `github.com/golang/mock` is archived: use the go.uber.org fork |
| HTTP seam, inbound | `net/http/httptest`: `httptest.NewRecorder()` with the real router's `ServeHTTP`, or `httptest.NewServer(router)` | Drives the real routing, middleware and encoding in process; for gRPC, `google.golang.org/grpc/test/bufconn` does the same |
| HTTP seam, outbound | `httptest.NewServer` as the remote, its `URL` given to the client under test | The test sees what was sent and fails on an unexpected path; no library |
| Database seam | testcontainers-go (MIT) with the real database engine | SQLite or a fake standing in for PostgreSQL or MySQL passes queries the real database rejects. On a developer machine, Docker Desktop needs a paid subscription in larger companies; Docker Engine on Linux, Podman or Rancher Desktop do not |
| Browser | Playwright through the front end's own TypeScript; playwright-go (MIT, community-maintained) only where the repository has no Node toolchain | One browser tool for every language in the repository |

No common pick here carries a commercial-licence trap except Docker Desktop above; check any GPL or AGPL module before it
is linked into a distributed product (the linter's GPL licence does not matter, it is not linked).

Red-green: `go test ./internal/orders -run '^TestAPaidOrderCancelledIsRefunded$' -count=1` runs one test (add
`/<subtest name>` to run one row of a table); see it fail on an assertion (not a compile error) before writing the code.

## Specification by example

Plain Go tests, no Gherkin runner, unless people who do not read Go write the scenarios (then godog, MIT). The layout is
the standard ADR "how tests are organised"; in Go:

| Spec | Go |
|---|---|
| Feature | a folder (package) in the one specs folder, named as its spec: `specs/order-cancellation/` for `docs/specs/order-cancellation.md` (`order_cancellation` and `OrderCancellation` are read the same) |
| Rule | an optional sub-folder |
| Background (the shared Given) | a helper in the feature's package that each scenario calls first, `func aPaidUnshippedOrder(t *testing.T) *Order` with `t.Helper()` |
| Scenario | a test function named as the situation and what happens, `func TestAPaidUnshippedOrderCancelledIsRefundedInFull(t *testing.T)` |
| Scenario outline | a table test inside that one function, `t.Run` per row |
| Example id | a line `Example: ORD-1` in the test function's doc comment |

Go has no annotations, and a test function's name cannot hold `ORD-1`. A doc comment line is read by `go/parser` without
running anything, stays with the function when it moves, shows in `go doc`, and `gofmt` leaves it alone:
```go
// A paid, unshipped order that is cancelled is refunded in full.
//
// Example: ORD-1
func TestAPaidUnshippedOrderCancelledIsRefundedInFull(t *testing.T) {
```
`grep -rn 'Example: ORD-1' specs` finds the scenario; `go test ./specs/order-cancellation -run '^TestAPaid'` runs it.

The specs import only the public entry of the system (its API or application package), never its internals or the
database. Put the internals under the entry's own `internal/` (`app/internal/store` behind `app`): `specs/` sits outside
`app/`, so a breach is a compile error. Where the internals are reachable from `specs/`, add a line to
`architecture-rules.txt`: `forbid path:specs/ -> example.com/shop/internal/store  # ADR-<n> scenarios use only the public entry`.

Setting it up:
1. A folder `specs/` in the module at the repository root, one package per feature under it.
2. `go/specs/specs_match_their_examples_test.go` into `specs/` (set `specFolder`). It reads every `_test.go` file under
   its own folder and fails when an example of an `Agreed` spec has no scenario, a scenario's id is in no spec, two
   scenarios prove one example, a scenario sits in another feature's folder, or a spec with open questions is `Agreed`
   or already has scenarios. The root for the specs is `SPEC_REPOSITORY_ROOT` when set, else the nearest folder above
   it holding `.git`.
3. The same test holds the layout: a test function under `specs/` without an `Example:` line, with two, or with a line
   that does not read as one (`Exmaple: ORD-1`, `Example: ord-1`) fails it, and so does a test function directly in
   `specs/` rather than in a feature folder. Only `TestSpecsMatchTheirExamples` itself is exempt.
4. Prove each bites: a scenario without an `Example:` line (fails naming the file and test); one directly in `specs/`
   (fails, outside a feature folder); an example added to an agreed spec with no scenario (fails naming the example);
   then remove each.
