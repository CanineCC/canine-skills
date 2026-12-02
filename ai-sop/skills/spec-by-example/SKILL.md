---
name: spec-by-example
description: "Turns a feature request into a short spec of rules and concrete examples (Given/When/Then, each with an id) plus the open questions the examples expose, gets the questions answered before any code, and turns every example into a failing scenario test that drives the build test-first. Also sets the repository up for it: the standard test-layout decision (a feature is a folder, a background a class, a scenario a test carrying its example id) and the checks that keep specs and scenarios in step. Use when someone asks for a new feature, writes a user story or requirement, wants BDD or specification by example, wants acceptance tests, or wants to know what 'done' means for a feature before it is built."
---

# Specify by example, then build to the examples

A feature described in prose sounds clear until someone asks which orders, when, and what happens to the money. Concrete
examples force those questions out while they are still cheap. This skill writes the spec as rules with examples and
open questions (`templates/spec.md` at the plugin root, two levels above this file), gets the questions answered, and
turns every example into a scenario test that fails first. The scenarios are plain tests in the project's own framework,
laid out by the standard decision `templates/standard-adrs/test-layout.md`, and checked so that every agreed example has
exactly one scenario.

## Words
- **rule**: one business rule in plain words. **example**: one concrete case of a rule, Given/When/Then, with an id
  (`ORD-1`) that never changes. **open question**: a case the examples do not decide.
- **Draft** / **Agreed**: a spec is Draft while it has open questions; nothing is built for it. Agreed when all are
  answered; from then on each example must have its scenario.
- **scenario**: the test that proves one example, at the system's public entry, carrying the example's id.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **Examples, not prose.** Every rule has at least one example that shows it and one that shows its edge or refusal. Each
  example is a single When with an observable Then: what the user or caller sees, never how the code does it.
- **Questions before code.** Every case the examples leave open is an open question, asked in one message with your
  suggested answer. An answer becomes an example. No scenario or production code is written while a question is open.
- **The person's words.** Rule and example names use the domain's words from the request, the glossary and the code's
  own names; never invented terms.
- **Plain tests unless non-developers write scenarios.** The scenarios are tests in the project's framework (the language
  file's "Specification by example" section gives the mapping). A Gherkin runner only when people who do not read the
  code write or maintain the scenarios.
- **Ids are permanent.** A removed example's id is not reused; a changed example keeps its id.
- **Do not commit unless asked.**

## Workflow
Note `git rev-parse --short HEAD`. On the first run in a repository, do step 1; for every feature, steps 2 to 5.

### 1. Set the repository up (once)
Read `.ai-sop/state.json`. If the standard `test-layout` is not recorded:
- Look at how tests are organised today (`git ls-files | grep -iE 'test|spec' | sed 's|/[^/]*$||' | sort | uniq -c | sort -rn | head -30`).
  An existing, consistent layout that already ties tests to examples wins: record it as an adopted ADR instead.
- Otherwise write the ADR from `templates/standard-adrs/test-layout.md` (next number in the ADR folder, Status `Proposed`,
  this repository's names filled in), show it, and set `Accepted` with the person's yes.
- Create the spec folder (`docs/specs/`) and the specs project or folder, following the language file: its reference only to
  the public entry, its example-id attribute or marker, its layout check and its specs meta-check. Prove each bites (the
  language file says how: a scenario without an id, a scenario outside a feature folder, an agreed example without a
  scenario).
- Record the standard (`standards`: id `test-layout`, version, ADR path) and the ADR in `.ai-sop/state.json`.

### 2. Write the spec
From the request, `templates/spec.md` → `docs/specs/<feature-in-kebab-case>.md`, Status `Draft`: the rules, two or more
examples per rule with ids (`### Example ORD-1: ...`, a short prefix for the feature and a number), and every open
question as `- [ ] ...` under `## Open questions` (the specs meta-check reads both). Read the code the
feature touches first: an example must not contradict behaviour that already exists unless the request changes it, which
then is an open question too.

### 3. Ask
Send the open questions in one message, each with your suggested answer and the example it would become. Write the
answers into the spec (`- [x] <question> <answer>`) and add their examples. When none is open, set `Status: Agreed`.

### 4. The outer loop: one scenario per example, red first
For each example, in the spec's order: write its scenario in the feature folder, in the background class its Given
describes, named as its When/Then, carrying its id. Run it and see it fail for the right reason (the behaviour is missing,
not a compile error in the test). Then build the behaviour with `test-first` (unit tests at the seams, red then green)
until the scenario passes. For a change that touches UI, the scenario runs in a real browser (Playwright, from the
language file) and its screenshot is looked at.

### 5. Done
Done is: every example of the agreed spec has exactly one scenario, all green; the specs meta-check green; no open
question. Reply with the spec's path, one line per example (id, scenario, green), and the questions that were answered
and how.

- [ ] The spec has rules, examples with ids and its open questions; no code was written while one was open.
- [ ] Every example has exactly one scenario carrying its id, seen red before green.
- [ ] The layout check and the specs meta-check are green.
- [ ] `.ai-sop/state.json` records the standard and its ADR.
