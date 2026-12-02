# TypeScript and JavaScript (Node)

Version: 2
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

This file covers TypeScript and JavaScript run on Node, and the TypeScript or JavaScript front end of any repository.
Install every tool as a dev dependency with the repository's package manager (npm, pnpm or yarn, whichever has the lock
file) and commit the lock file.

TypeScript version: TypeScript 7.0 ships no JavaScript API, and the linter and architecture tools below need one
(typescript-eslint supports below 6.1, dependency-cruiser 7.1 onward, as of December 2026). Where either is used, keep
`typescript` at 6.0.x until both support 7; the compiler options below are the same in both.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation,
the build, lint or test fails naming the decision, remove it, green).

### 1. The compiler or type checker
- **Layers as projects.** A layer that must not know another is its own TypeScript project without a reference to it. Each
  layer has a `tsconfig.json` with `"composite": true` and `"include": ["."]`; `references` lists only the layers it may use;
  the root `tsconfig.json` has `"files": []` and references every layer; build with `tsc --build`. A file importing a layer
  it does not reference fails with `TS6307` ("is not listed within the file list of project"):
  ```json
  { "compilerOptions": { "composite": true, "strict": true, "outDir": "../../dist/infrastructure" },
    "include": ["."], "references": [{ "path": "../domain" }] }
  ```
  In a workspace (npm, pnpm or yarn workspaces), a layer can instead be its own package: a package not listed in
  `dependencies` cannot be imported, and its `exports` map hides everything but its public entry (with
  `"moduleResolution": "nodenext"` or `"bundler"`, a deep import does not resolve).
- **Visibility.** Export only what the module's public entry needs; `#private` fields and `private` members for the rest;
  a package's `exports` map for what other packages see.
- **The type system.** An ADR about values (an id is never a bare `string`, money is never a `number`) becomes a branded
  type: `type MemberId = string & { readonly __brand: 'MemberId' }`, made only by one function that checks it. A wrong
  value then does not compile.
- **Strict mode.** `"strict": true` (null checks, no implicit `any`, `unknown` in `catch`), plus `"noUncheckedIndexedAccess":
  true`, `"exactOptionalPropertyTypes": true`, `"noImplicitOverride": true`, `"noFallthroughCasesInSwitch": true`. On an
  existing codebase, turn strict on per project (layer) and widen it over time; record the projects not yet covered as the
  ADR's exceptions.
- **JavaScript.** Plain JavaScript gets the same checker: `"allowJs": true, "checkJs": true` with JSDoc types, and
  `tsc --noEmit` in the build. Without it there is no compile rung; start at rung 2.

### 2. A linter rule set to error
ESLint (flat config, `eslint.config.mjs`) with typescript-eslint for TypeScript. Every rule an ADR needs is `'error'`, its
message names the ADR, and unused disable comments are errors:
```js
import { defineConfig } from 'eslint/config';
import tseslint from 'typescript-eslint';

const banned = { paths: [{ name: 'moment', message: 'ADR-0009 dates use Temporal, never moment' }] };

export default defineConfig(
  tseslint.configs.recommended,
  {
    linterOptions: { reportUnusedDisableDirectives: 'error' },
    rules: {
      // Banned APIs: "never Date.now(), use the clock"
      'no-restricted-syntax': ['error',
        { selector: "CallExpression[callee.object.name='Date'][callee.property.name='now']",
          message: 'ADR-0007 time comes from the Clock, never Date.now()' }],
      'no-restricted-globals': ['error', { name: 'fetch', message: 'ADR-0008 outgoing HTTP goes through the HttpClient' }],
      // A package nothing may import
      'no-restricted-imports': ['error', banned],
    },
  },
  {
    // A folder that must not use a package. A later block replaces a rule's options, so repeat the global ones.
    files: ['src/domain/**'],
    rules: {
      'no-restricted-imports': ['error', { ...banned, patterns: [{ group: ['typeorm', 'typeorm/*', 'pg'],
        message: 'ADR-0004 the domain knows nothing about how it is stored' }] }],
    },
  },
);
```
Today's breaches of a linter rule: `npx eslint . --suppress-rule <rule>` writes `eslint-suppressions.json` (a count per file
and rule): a new breach in that file, or in any other, fails; a suppression that no longer occurs fails the run ("There are
suppressions left that do not occur anymore") until `npx eslint . --prune-suppressions`. Never run with
`--pass-on-unpruned-suppressions`. Anything else the syntax tree can show (a handler that must be exported from its
feature's index) is a `no-restricted-syntax` selector, or a small local rule in the config
written test-first with ESLint's `RuleTester`.

### 3. An architecture check
For "files under this path must not use that module or package", with today's breaches listed one per breach:
dependency-cruiser. See "The architecture rule" below. Also for no dependency cycles (`circular: true`) and for module
boundaries across the whole repository (through `lock-boundaries`).

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it, named
after the decision.

## A build red before the setup

Exempt the named item, never the class:
- **A vulnerable package.** First try to fix it: update the direct dependency, or pin the fixed transitive version with
  `overrides` (npm), `pnpm.overrides` or `resolutions` (yarn) in `package.json`. With no fixed release, exempt that one
  advisory by its id: with pnpm, `"pnpm": { "auditConfig": { "ignoreGhsas": ["GHSA-xxxx-xxxx-xxxx"] } }`; with npm (which
  has no per-advisory ignore), run the audit with better-npm-audit (MIT) and list the advisory in `.nsprc` with a note and an
  expiry: `{ "GHSA-xxxx-xxxx-xxxx": { "notes": "<package>: no fixed release; we do not call <function>", "expiry": "2027-03-01" } }`.
  Never `--audit-level`/`--level` raised, `--module-ignore` (`-m`), `npm config set audit false` or `|| true`: each lets
  every future advisory of that class through.
- **A type error in one place.** `// @ts-expect-error <reason>` on the line before (it fails once the error is gone, unlike
  `@ts-ignore`). Never `"strict": false`, `"noImplicitAny": false`, `"skipLibCheck"` added to hide it, or a file excluded.
- **A lint error in one place.** `// eslint-disable-next-line <rule> -- <reason>` (with `reportUnusedDisableDirectives:
  'error'` it fails once unused), or the suppressions file above for a baseline. Never the rule set to `'warn'` or `'off'`,
  `--quiet`, or `--max-warnings` raised.
- **A failing test.** `it.skip('<title>', ...)` for that one test with a comment holding the reason and the question for
  the person. Never a file or folder excluded in the runner's config, `--passWithNoTests` to hide it, or `--bail` tuning.

## The architecture rule

dependency-cruiser (MIT) makes "files under this path must not use that" a failing check with the ADR in the message. It
keeps today's breaches in a known-violations file, one entry per file, dependency and rule; with
`baseline.staleEntriesSeverity: 'error'` an entry that matches nothing any more fails too, so the list can only shrink.

1. `npm install --save-dev dependency-cruiser` (it reads TypeScript through the `typescript` package; see the version note
   at the top). Copy `typescript/architecture/.dependency-cruiser.cjs` next to this file to the repository root.
2. Write the rules in its `forbidden` list, one per decision and folder, each naming its ADR in `comment`:
   ```js
   { name: 'adr-0002-domain-depends-on-nothing-outward',
     comment: 'ADR-0002 the domain depends on nothing outward',
     severity: 'error',
     from: { path: '^src/domain/' },
     to: { path: '^src/(infrastructure|api)/' } },
   { name: 'adr-0004-models-know-nothing-about-storage',
     comment: 'ADR-0004 models know nothing about how they are stored',
     severity: 'error',
     from: { path: '^src/models/' },
     to: { path: 'node_modules/(typeorm|pg)/' } },
   ```
   `from.path` and `to.path` are regular expressions on paths from the root; a package is `node_modules/<name>/`. Path
   aliases from `tsconfig.json` are resolved (`options.tsConfig`); type-only imports count (`tsPreCompilationDeps`). A rule
   whose comment names no ADR, or whose severity is not `error`, stops the run. In a repository without TypeScript, remove
   `tsConfig` and `tsPreCompilationDeps` from the options.
3. Add the check where the tests run (`package.json`), and run it in CI with the tests:
   ```json
   "lint:architecture": "depcruise src --config .dependency-cruiser.cjs --ignore-known --output-type err-long"
   ```
   List every source folder after `depcruise` (for example `src specs`).
4. Today's breaches become the baseline, once, when the rules are written; then the check is green:
   `npx depcruise src --config .dependency-cruiser.cjs --baseline` writes `.dependency-cruiser-known-violations.json`
   (commit it; `--ignore-known` needs the file even when it is `[]`). Never run `--baseline` in its default mode again: it
   adds new breaches. When a breach is fixed the check fails on the stale entry;
   `npx depcruise src --config .dependency-cruiser.cjs --ignore-known --output-type markdown` lists it under "Stale entries
   in the baseline", and `npx depcruise src --config .dependency-cruiser.cjs --baseline --baseline-mode shrink-only` removes
   it.
5. Prove it bites: add a file under a forbidden path that imports a forbidden module (fails with the rule's name and ADR),
   delete it (green); add an entry to the known violations for a file that does not have that dependency (fails, "stale
   known violations"), delete it (green).
6. Record in the ADR: `` - `architecture-test`: `.dependency-cruiser.cjs` rule adr-0002-domain-depends-on-nothing-outward,
   run by npm run lint:architecture; exceptions: <count> ``.

## The ADR meta-check

`typescript/adrs-are-enforced/adrs-are-enforced.test.ts` goes into the existing tests (set `ADR_FOLDER` at its top). It
is a Vitest test; with Jest, import `test` from `'@jest/globals'` instead (nothing else changes); rename it to the
pattern the runner collects (for example `.spec.ts`). It finds the repository root from `ADR_REPOSITORY_ROOT` or the
nearest `.git` above the working directory. It reads every ADR's status in any common form (`Status: X`, `**Status:**
X`, a `## Status` heading, a `| Status | X |` table row, `status:` in front matter) and fails on an ADR whose status
cannot be read. For an accepted ADR it reads the lines under "## Enforced by", or, for an adopted ADR kept in its own
format, under `## <file name>` in the register `<ADR folder>/enforced-by.md`, and fails when there is no line, a line
has an unknown kind, a line names a file that does not exist (`path:line` and `path#Name` are read as `path`), or a
`review-only` line gives no reason. The message names the ADR file. Proposed and superseded ADRs are not checked;
`README.md`, `template*` and the register are not ADRs. Prove it bites: set one accepted ADR's only enforcement line to
a file that does not exist, run the test (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works (Jest, Mocha, node:test). Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | Vitest (MIT) | Plain functions, TypeScript and ESM without configuration, Jest's API, watch mode, one test runs from the command line; the most common choice in new TypeScript code. Keep Jest (MIT) where it is set up |
| Assertions | Vitest's `expect` | Failure messages show expected and actual with a diff; nothing to add |
| Test doubles | Hand-written fakes; `vi.fn()` and `vi.spyOn()` where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). Avoid `vi.mock` of the code's own modules: it couples the test to file paths |
| HTTP seam | supertest (MIT) against the app's request handler, or the framework's own in-process call (Fastify `app.inject`, Hono `app.request`, Nest `Test.createTestingModule` with supertest); MSW (MIT) for outgoing calls | Drives the real routing, validation and serialisation in process. MSW intercepts `fetch` and Node's HTTP at the network layer; nock before version 14 does not see `fetch` |
| Database seam | Testcontainers for Node (MIT), for example `@testcontainers/postgresql` | The real engine; an in-memory substitute (pg-mem, SQLite for Postgres) passes queries the real database rejects |
| Browser | Playwright Test (`@playwright/test`, Apache-2.0) | Auto-waiting, traces, one test from the command line; one browser tool for every language. Cypress's runner is MIT but parallel runs and recording need its paid cloud service |

Red-green: `npx vitest run <path/to/file.test.ts> -t "<test name>"` runs one test (Jest: `npx jest <path> -t "<name>"`;
Playwright: `npx playwright test <path> -g "<name>"`); see it fail on an assertion (not a type or import error) before
writing the code.

## Specification by example

Plain tests in the repository's runner, no Gherkin runner, unless people who do not read TypeScript write the scenarios
(then `@cucumber/cucumber`, MIT). The layout is the standard ADR "how tests are organised"; in TypeScript and JavaScript:

| Spec | Test code |
|---|---|
| Feature | a folder in the one `specs/` folder (or specs package), named as its spec: `specs/order-cancellation/` for `docs/specs/order-cancellation.md` |
| Rule | an optional sub-folder |
| Background (the shared Given) | a `describe` with `beforeEach` that sets up the Given, or a setup module in the feature folder (`given-a-paid-order.ts`) |
| Scenario | one `it` or `test` |
| Scenario outline | `it.each(table)('[ORD-2] ... %s', ...)`: one example, one parameterised test |
| Example id | the fixed prefix `[ORD-1] ` at the start of the test's title |

The example id is a title prefix, not a helper wrapper: it works the same in Vitest, Jest and Playwright, shows in every
report and failure, and `-t "ORD-1"` runs that one scenario. The title is a plain string literal; `it.todo` proves nothing.

The specs reach only the public entry of the system (its API or application layer), never its internals or the database:
in a workspace, the specs are their own package that depends on the app package, whose `exports` map exposes only that
entry (a deep import does not resolve); otherwise a dependency-cruiser rule naming the test-layout ADR:
`from: { path: '^specs/' }, to: { path: '^src/', pathNot: '^src/index\\.ts$' }`.

Setting it up:
1. A folder `specs/` at the root (or a workspace package), collected by the runner (Vitest's default pattern collects
   `specs/**/*.test.ts`), with the public-entry rule above.
2. `typescript/specs/specs-match-their-examples.test.ts` to the root of that folder; set `SPEC_FOLDER` (the spec documents)
   and `SPECS_FOLDER` (the scenarios) at its top. With Jest, import `test` from `'@jest/globals'`. It finds the root from
   `SPEC_REPOSITORY_ROOT` or the nearest `.git`. It fails when an example of an `Agreed` spec has no scenario, a scenario's
   id is in no spec, two scenarios prove one example, a scenario sits in another feature's folder (the folder's name in
   kebab case against the spec's file name), or a spec with open questions is `Agreed` or already has scenarios.
3. The layout rules are in the same check: a test in `SPECS_FOLDER` whose title does not start with an example id, or whose
   title is not a plain string, fails; a test file directly in `SPECS_FOLDER` (outside a feature folder) fails. Only the
   meta-check's own file is exempt.
4. Prove each bites: a scenario without an id (fails, "carries no example id"); a test file in the root of `SPECS_FOLDER`
   (fails, "outside a feature folder"); an example added to an agreed spec with no scenario (fails naming it); then remove
   each.
