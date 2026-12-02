---
name: test-first
description: "Builds a feature or fixes a bug test-first (red, then green, one vertical slice at a time) in a way that keeps the codebase from sliding back: tests at the seams that matter, written to this repository's conventions, new code that reuses what already exists instead of copying it, respects the dependency direction and avoids the mistakes this code has had before, and leaves the touched code no worse. Use when someone wants to build or fix something with tests first, mentions TDD or red-green, or asks for a change done properly with tests."
---

# Test-first, without bringing the slop back

Red, then green, one slice at a time, at seams agreed up front. On top of the loop, three things a fast AI change usually gets
wrong and this skill makes it get right: it reuses the helper that already exists instead of writing a new one, it keeps the
dependency direction and the project's conventions, and it does not repeat a mistake this code has already been fixed for.
The result is a change the person can merge: tests that fail for the right reason, code that passes them, and a short report.

## Words
- **seam**: the public interface a test drives (a function, an HTTP route, a CLI command, a component), where behaviour is
  observed without reaching inside. **slice**: one behaviour, one test, the least code that passes it. A **good test** reads
  like a specification, survives a refactor, and takes its expected value from an independent source (a literal, a worked
  example, the spec), never by recomputing it the way the code does.

## Rules
- **Few, batched calls.** Every turn re-reads the whole conversation, so the number of calls drives time and cost. Run all
  of a step's shell commands in one call (`;`-separated, each preceded by an `echo '== <what>'` header), open several files in
  one call (`sed -n` ranges, `head`), and never re-read what you already have.
- **Seams first, then the loop.** Before any test, write down the seams under test, each with one line on what it catches and
  what it misses, and the slices in order. The person's words win; when they are away, choose and state your choice. Test at
  seams only: never private functions, never internal collaborators mocked (mock only what crosses a process boundary: network,
  clock, randomness, a paid API), never the database queried behind the interface's back.
- **The example first, for a feature.** When the change builds behaviour a spec describes (`docs/specs/<feature>.md`, rules
  with Given/When/Then examples and ids), the outer loop comes first: the example's scenario test at the system's public
  entry, carrying the example's id, seen red; then the slices below until it is green. A spec with open questions is not
  built: ask them first. Without a spec, a new feature gets one first when the `spec-by-example` skill is installed.
- **UI is done in a browser.** A change that touches what a user sees is not done until a real browser run (Playwright)
  of the affected flow passes and its screenshot has been looked at; paste the run's output in the report.
- **Red before green, every slice.** Run the new test and see it fail for the expected reason (an assertion, not an import
  error) before writing the code; then the least code that passes; then the next slice. Paste the red and the green outputs
  in the report, short.
- **Reuse before you write; the smallest change otherwise.** Before adding a function, type, constant table or block of more
  than a few lines, search for it (step 2); call what exists. A second copy of existing logic is a defect even when its tests
  pass. But do not restructure existing code beyond the ask: no new shared abstraction extracted from code that already works
  unless the change itself would otherwise copy it. The smallest change in the project's existing style that fixes the
  behaviour, fully, wins.
- **Fix tooling defects at their general rule.** When a generator, analyzer or script mishandles the new code (drops a type,
  misses a case), fix the general rule that fails (the method list it does not know, the pattern it does not parse), with a
  test, so every other place gains too; never add a special case for the one name you introduced.
- **Keep the direction.** New imports follow the dependency direction the project has: grep the new import lines against the
  layers the project documents (ADRs, architecture tests, folder names) and against what the module already imports. A new cycle or an inner part depending on an outer one is fixed, or
  the report says why it is intended.
- **Everything that must change with the code changes, at its source.** Generated files (API contracts, clients, types,
  schemas, migrations, snapshots, translations) are regenerated with the project's own generator, never edited or
  hand-patched; if the generator gets the new code wrong, fix the generator. Docs and changelogs the project updates for a
  behaviour change are updated. The project's own check scripts (codegen checks, contract checks, i18n) pass.
- **No known mistake again.** Read the fixes already made in the files you touch (step 2's history); the new code does not add another instance of the same kind (e.g. a swallowed exception where the file was fixed for
  that, input reaching a query unchecked, a function growing past the size the area was split to escape).
- **Leave it no worse.** After green, refactor only what you touched and only with all tests green: remove duplication you
  introduced, name things in the project's domain words. Unrelated clean-up is a note in the report, not a change.
- **Keep every caller's contract.** Before changing a function, list who calls it and what each expects on input the change
  did not set out to change; that behaviour stays, pinned by a characterization test written and passing before the change.
- **Tests decide by themselves.** Expected values come from a literal or the spec, never from a live service, network or
  clock: stub what crosses a process boundary and assert what the code passed to it.
- **The project's conventions win.** Test framework, file location, naming, fixtures and helpers are copied from the nearest
  existing tests. Use the project's own commands to run tests, lint and type-check. Do not commit unless asked.
- **A framework where there is none.** If the repository has no tests yet, take the test framework, assertion library and
  layout from the language file (`languages/<language>.md`, two levels above this file, when present), else the language's
  most common framework, and say which in the report.

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 7 in order.

### 1. The ask and the rules
Restate the behaviour wanted in one or two sentences, with its edge cases. Read CLAUDE.md/AGENTS.md, CONTRIBUTING, the glossary
and ADRs for the area, and how tests run here (CI file, `package.json`, `pyproject.toml`, `Makefile`, test project). Find the
nearest existing tests to the code you will touch (`git grep -l <symbol> -- '*test*' '*spec*'`) and read two of them: they set
the framework, fixtures, naming and style you copy.

### 2. The area, as the whole repository sees it
Locate the code the change lives in: its module, what that module imports and who imports it (`git grep -n` on its name).
Then:
- Reuse search: for each thing you expect to write, `git grep -nE '<verb>|<noun>'` on its likely names and on one distinctive
  line of logic. Write down what you will call instead of
  writing.
- History of the area: `git log --no-merges -i -E --grep='fix|bug|revert' --format='%h %s' -n 15 -- <files>`: a past fix the
  change must not undo, and the kind of mistake it fixed. A copy of the code you fix (`git grep -nF` a distinctive line) gets
  the same fix and the same test, or a reason it differs.
- What changes with this code: the files earlier commits to it touched as well (`git log --format=%h -n 40 -- <file>`, then
  `git show --stat` of the ones like this change), generated artifacts and their generators (`git ls-files | grep -iE
  'generated|\.gen\.|openapi|contract|_pb2|migrations'`, the `generate`/`codegen`/`check:*` scripts in `package.json`,
  `Makefile` or CI), and docs or changelogs updated with behaviour changes (`git log --format=%h -n 30 --
  'CHANGELOG*' 'docs/**/upgrad*' | head`). List what this change will need besides code and tests.

### 3. Seams and slices
List the seams (what each catches, what it misses) and the slices in order: the simplest happy path first, then each edge case
and error mode, the update path as well as create, then the bug's reproduction if this is a fix (the fix's first test reproduces the bug at the seam a user hits).

### 4. The loop
For each slice: write one test at its seam, run it (red, for the expected reason), write the least code that passes, run it
(green), run the neighbouring tests. Reuse what step 2 found. When a slice needs a new dependency between modules, check it
against step 2's direction first.

### 5. Leave it no worse
With all tests green: remove any duplication you introduced, align names with the domain words, keep functions within the
size of their neighbours. Then run the project's full relevant checks: the test files for the area, lint and type-check as CI
runs them. Regenerate every generated artifact step 2 listed with the project's generator and run its check script; a wrong
regeneration is fixed in the generator's general rule, with its own test; regenerate everything it affects, including files
outside this change that were wrong for the same reason. Update the docs or changelog the project updates for such a
change. Check every added import line against the direction from step 2. Fix any new cycle or outward dependency, or state why it is intended.

### 6. Check against the known mistakes
Re-read your diff against step 2: no new instance of a kind the area was flagged or fixed for, no copy of existing logic
(`git grep -nF` two distinctive lines of each new block), no past fix undone. Fix what you find, with a test if it is
behaviour.

### 7. Report
```markdown
# <What was built or fixed>
**Result:** <one sentence: behaviour now, tests green, checks run.>
## Tests
<One line per test: its file and name, what it catches, red reason then green. Scenarios first, with their example ids.>
## Browser
<For a UI change: the flow run in a real browser, the command, its output, and what the screenshot showed. Else "no UI".>
## Reused, not rewritten
<What existing code the change calls instead of copying, or "nothing to reuse: searched for X, Y".>
## Checks
<Commands run and their result: tests, lint, type-check, the dependency check.>
## Also changed
<Generated files regenerated (with the command), generator fixes, docs or changelog, or "nothing else needed: <why>".>
## Notes for the person
<Anything left: a follow-up, a clean-up seen but not done, a decision taken on their behalf.>
```
Keep the report under about 40 lines and about the code: no talk about this session's tools, setup or environment.
- [ ] A feature with a spec: every example's scenario carries its id and was seen red, then green; a UI change passed a
  real browser run whose screenshot was looked at.
- [ ] Every test was seen red, then green; no test mocks an internal collaborator or recomputes its expected value; no new copy
  of existing logic; generated files regenerated by their generator and its check green; dependency check clean or explained; the full relevant tests, lint and type-check pass; the diff touches
  only what the change needs.
