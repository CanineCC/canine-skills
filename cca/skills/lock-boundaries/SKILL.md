---
name: lock-boundaries
description: "Locks the module boundaries a codebase has today into a check that runs on every change in the project's own tests or CI, so the structure cannot erode again: which parts may depend on which, no new dependency cycles, internals reached only through their public entry, with today's known exceptions listed so the check passes now and only new breaches fail. Picks the tool that fits the language (dependency-cruiser, import-linter, ArchUnit, NetArchTest/ArchUnitNET, depguard and others) and proves the rules bite. Use when someone wants to stop architecture drift, keep layers or modules apart, enforce dependency rules, protect a clean-up, or add architecture tests."
---

# Lock the boundaries the code has now

A clean-up that is not locked in erodes: one convenient import at a time. This skill turns the structure the repository has
today into rules a tool checks on every change, in the project's own test run or CI. It locks what IS (so the check is green
today and stays useful), forbids what would make it worse, and lists today's exceptions by name so they can only shrink.

## Words
- **module**: a build unit, namespace or package, with the layer its name asserts (Domain, core, model, store are inner; UI,
  web, CLI, infrastructure are outer). A dependency **cycle**: modules that import each other, directly or through others.
- **boundary rule**: one forbidden dependency ("`store` must not import `server`"), one **cycle rule** (no new cycle), or one
  **entry rule** (outside code imports a package only through its public entry). **exception**: a dependency that breaks a
  rule today, listed by name in the config with a comment; it may disappear, never grow. **bites**: a deliberate violation
  makes the check fail, and removing it makes it pass.

## Rules
- **Few, batched calls.** Every turn re-reads the whole conversation, so the number of calls drives time and cost. Run all
  of a step's shell commands in one call (`;`-separated, each preceded by an `echo '== <what>'` header), open several files in
  one call (`sed -n` ranges, `head`), and never re-read what you already have.
- **The structure comes from the code.** Map the whole structure once (layers, cycles, who depends on whom) from the import
  lines; confirm each rule you write against the code itself with the tool you install. A boundary
  the code breaks in many places is still locked: today's breaching dependencies go into a baseline that may only shrink, so
  the most tangled boundary, where drift is likeliest, stops getting worse today; the refactor that would empty the baseline
  goes in the report as a proposal.
- **Green today, red on the next breach.** The check must pass on HEAD, with today's breaches as named exceptions, and must
  fail on a new one. Never weaken a rule to make it pass; list the exception instead. Exceptions are per dependency (from
  file, to file), never a whole file or folder excluded from a rule: an exempt file must still fail on a NEW breach. For
  cycles, use the tool's own baseline of known violations where it has one (dependency-cruiser `--ignore-known` with a
  baseline file, import-linter `ignore_imports` per import, ArchUnit `FreezingArchRule`), so every new cycle fails,
  including one through a file that already has one; summarise the baseline by root cause in the report.
- **The project's own check.** The rules run where the project already runs its tests or lint, locally and in CI, on every
  change.
- **Fit the language and the repository.** Pick the tool by language and what the project already uses; prefer a test in the
  existing test suite (no new CI job) for compiled languages, a lint step for scripting languages:
  TypeScript/JavaScript `dependency-cruiser` (or `eslint-plugin-boundaries` if ESLint is the umbrella); Python `import-linter`
  (contracts: `layers`, `forbidden`, `independence`); Java/Kotlin `ArchUnit` (JUnit test); C# `NetArchTest.Rules` or
  `ArchUnitNET` (xUnit/NUnit test); Go `depguard` in golangci-lint or `go-arch-lint`; Rust `cargo-deny` bans plus module
  privacy; PHP `deptrac`. An existing architecture check is extended, never replaced.
- **Small and installable.** Add one dev dependency and one config or test file per module system, keep long rule tables
  readable (one small data file or a table at the top); touch no production code; leave lock files churn-free beyond the
  added package (use the project's own package manager version). Use the package
  manager and versions the repository already uses (lock file, central version file). Do not commit unless asked.
- **Few rules that matter.** Lock the boundaries whose breach would hurt: layer direction (domain or core must not reach UI,
  web, CLI or infrastructure), the cycles (none new), the contexts the code keeps apart, and public entries of packages that
  have them. Five to fifteen rules; a rule nobody would breach is noise.

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 6 in order.

### 1. What the repository has and runs
Languages and build: `git ls-files | sed 's/.*\.//' | sort | uniq -c | sort -rn | head`. The package manager and lock, the test
command CI runs (`.github/workflows/*`, `Makefile`, `package.json` scripts, `pyproject.toml`, `pom.xml`, `*.sln`), and any
existing architecture or import rules (`.dependency-cruiser*`, `.importlinter`, `[tool.importlinter]`, `*ArchTest*`,
`ArchRule`, `deptrac.yaml`, `depguard`). Read the ADRs and docs on structure (`git ls-files | grep -iE 'adr|architecture|design'`):
a documented intended dependency direction is a rule candidate even if the code breaks it in a few places.

### 2. The structure
The repository's own documented boundaries (step 1) come first. Then map the modules and who imports whom in one call: per
build unit or top-level package, its import lines (`git grep -hE '^\s*(using|import|from|require\() ' -- <unit> | sort | uniq -c |
sort -rn | head -40`), so each dependency between modules has a count; note the pairs that import each other (cycles) and the
inner modules with outer dependents. Then the history of the structure:
`git log --no-merges -i -E --grep='cycle|circular|layer|decoupl|boundar|move .* to|extract' --format='%h %ad %s' --date=short
--since=12.months | head -20`: a past clean-up names a boundary the team chose; lock it first.

### 3. Choose the rules
Candidates, each with its evidence:
- layer direction: modules whose asserted layer is inner (Domain, core, model, store) and their outer dependents;
- no new cycles: each existing cycle becomes a named exception;
- contexts: pairs of contexts with few or no edges between them (a boundary that holds today);
- entries: packages with a clear public entry (`index.ts`, `__init__.py` with `__all__`, `internal` folders, `Internal`
  namespaces) whose internals other packages reach only rarely;
- packaging boundaries: separately published parts (sub-distributions, `libs/*`, workspace packages, a slim client or SDK
  built from a subset) must not import what they do not ship (`git ls-files | grep -E '(^|/)(setup\.py|pyproject\.toml|package\.json|\.csproj|pom\.xml)$'`
  beyond the root: read what each includes);
- every module system in the repository: a backend in one language and a client or front end in another each get their
  own rules with their own tool (and an existing numeric or partial check is tightened into rules, not left beside them);
- documented rules from step 1.
Prefer at least one rule that also catches indirect (transitive) dependencies for the cleanest layers (import-linter `layers`
without `allow_indirect_imports`, dependency-cruiser `reachable`), so a leak through a middle module still fails.
For each candidate, list today's breaches: every import it would break (`git grep -nE` on the import lines of one side naming
the other), or the tool's own report in step 4.
Up to a handful: the rule plus named exceptions. More: the rule plus a shrink-only baseline of today's breaching edges
(dependency-cruiser `--baseline` with a script that refuses growth, import-linter `ignore_imports`, ArchUnit
`FreezingArchRule`), and the refactor that would empty it as a proposal with the count. Every path a rule names exists.

### 4. Install and write
Add the tool as a dev dependency with the repository's package manager, or the test package to the existing test project.
Write the rules in the tool's normal place (`.dependency-cruiser.cjs`; `[tool.importlinter]` in `pyproject.toml` or
`.importlinter`; an `ArchitectureTests` class in the existing test project), each rule with a one-line comment saying why it
exists, all rules in one place in the file, and the exceptions under one header comment (`existing on <date>: remove each when
fixed; never add one`). Wire it into the command CI already runs
(the lint or test script); if that needs a CI file change, make the smallest one, matching the file's style.

### 5. Prove it bites
Run the check: it must pass on HEAD. Then for at least two rules (one layer or forbidden rule, the cycle rule if any): add a
temporary violating import in a real file, run the check, see it fail naming that rule, remove the import, see it pass. Paste
the three outcomes (pass, fail with the rule's name, pass). A rule that does not fail is wired wrong: fix it before finishing.
If the tool cannot run here (no network, a build that takes over 15 minutes), say exactly what you ran and what remains.

### 6. Tell the AI and the team, then report
Add one line to the instruction file the project's AI reads (`CLAUDE.md`, else `AGENTS.md`), inside any house-rules markers
if present: `Module boundaries are checked by <command>; do not add an exception to make it pass: fix the dependency or ask.`
Then reply, short and about the code: the rules (one line each, with why), the exceptions (count, and the largest), the proposals left out (with their
breach counts), the files changed, the command, and the bite proof. Plain words, no check ids or scores.
- [ ] Check passes on HEAD; failed on each deliberate breach with the rule's name; no production file changed; every
  exception named, none hidden by a wildcard.
