---
name: adr-enforce
description: "Makes every accepted architecture decision (ADR) fail the build when it is broken: for each ADR, the strongest check the language allows (a compile error first, then an analyzer set to error, then an architecture test, then a behaviour test), today's breaches listed so the check is green now and only new ones fail, every check proven to bite with a planted violation, and a meta-check that fails when an ADR names no enforcement or names one that does not exist. Use when someone wants ADRs enforced, architecture rules checked by the compiler or tests, decisions that cannot erode, or after adr-discover or adr-target wrote ADRs."
---

# Make every decision a check that bites

An ADR nobody checks is a wish: the next fast change breaks it and nothing says so. This skill gives each accepted ADR the
strongest check its language allows, proves the check fails on a planted breach, writes what enforces it into the ADR's
"Enforced by" section (`templates/adr.md` at the plugin root, two levels above this file), and installs a meta-check so an
ADR can never again be without one.

## Words
- **rung**: how strongly a check holds, strongest first: `compile` (a breach does not compile), `analyzer` (a breach is a
  build error from an analyzer or linter set to error), `architecture-test` (a test over the whole code base),
  `behaviour-test` (a test at a seam showing the behaviour), `review-only` (no check can decide it, said honestly).
- **bites**: a planted breach fails the build or test, naming the decision; removing it passes.
- **baseline**: today's breaches, listed per breach so the check passes now; it may only shrink.
- **meta-check**: a test in the repository that reads every accepted ADR's "Enforced by" lines and fails when an ADR has
  none, names an unknown kind, names a file that does not exist, or says `review-only` without a reason.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **The strongest rung that can express the decision.** Read the language file for each language in the repository
  (`languages/<language>.md` at the plugin root): it lists, per rung, the tools and how to install them. Use a weaker rung
  only when the stronger cannot express the decision, and say why in the ADR.
- **Green today, red on the next breach.** Never weaken a rule to make it pass; list today's breaches in the baseline the
  tool supports (per breach, never a whole file or folder exempted). Never fix production code in this skill: the baseline
  is how a target decision holds before the code is moved.
- **Proven, not claimed.** A check counts only after it bit: plant a breach in a real file or a new one, run the build or
  test, see it fail naming the decision, remove the breach, see it pass. Record the date in the state file.
- **The check decides the rule, not one way of breaking it.** List every way the rule can be broken before choosing the
  check: the way today's breaches are written (a forbidden type reached through a navigation property, a helper or a
  base class, not only by name), another API or library that does the same, the rule's wiring (a middleware, filter or
  registration removed or reordered, not only the class itself), a string the check matches written differently. Plant
  each; a check that misses one is weak: widen it, add a second check, or name the gap in the ADR's Enforced by line.
- **Adopted ADRs keep their text.** An ADR that existed before (origin `adopted`) is not edited to add an "Enforced by"
  section: its lines go in the register `enforced-by.md` in the ADR folder, under a heading `## <its file name>`, in the
  same `- \`kind\`: \`path\` ...` form. The meta-check reads the register for an ADR without its own section.
- **Existing checks are extended, never replaced.** An existing architecture test, linter rule or analyzer that covers an
  ADR is recorded as its enforcement after a bite proof. Module boundaries go through `lock-boundaries`.
- **Every language the repository uses.** A decision the code keeps in more than one language gets a check in every
  language, each from its own language file; a part left without one is named in the ADR's Enforced by line.
- **Honest `review-only`.** A decision no tool can decide ("names follow the domain's words") is `review-only` with what a
  reviewer looks for. Never a fake check that passes whatever happens.
- **One place the AI reads.** Add to the instruction file (inside the ai-sop block when there is one): the build command
  that runs the checks, and "never add an exception to make a check pass: fix the code or ask".
- **Do not commit unless asked.**

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 6 in order.

### 1. The decisions and what checks them today
Read `.ai-sop/state.json` and every ADR with Status `Accepted`. For each: its decision, its "Enforced by" lines, and its
listed exceptions. Find the checks that already exist (architecture tests, linter and analyzer configs, banned-API files)
and which ADR each covers. List the languages in the repository and read their language files.

### 2. A rung per decision
For each ADR, choose the strongest rung that can express it, from the language file:
- dependency direction between build units: `compile` (no reference) or `lock-boundaries`;
- "this folder or namespace must not use that": the language's analyzer or linter rule;
- "never call this API": the language's banned-API tool;
- a value that must never be a bare primitive: `compile` through a type;
- conventions over a whole layer: `architecture-test`;
- behaviour: `behaviour-test` at the seam.
Write down the rung, the tool, and why no stronger rung fits.

### 3. Install and write the checks
Install each tool once (the language file says how), as a dev dependency with the repository's package manager and
versions. Write each rule with a comment naming its ADR. Build or run it: today's breaches fail. Turn them into the
baseline (the language file gives the command where the tool has one), then run again: green.

### 4. Prove each check bites
For every check: plant a breach (a new file under the forbidden folder using the forbidden thing, a call to a banned API, a
reference added), run, paste the failure naming the ADR, remove the breach, run, see it pass. For a baseline: add a line
for a breach that does not exist and see it fail where the tool supports that, or show a new breach in an excepted file
still fails. A check that does not fail is wired wrong: fix it before going on. Plant every way of breaking the rule from
the list (at least the way today's breaches are written, and the wiring for a rule a pipeline or registration keeps);
a test of a component that passes when the component is no longer used proves the component, not the rule. When the
checks are in place, hand the ADRs and the code to a judge who did not write them (a separate session given only the
repository, never your notes) and ask, per ADR, whether a breach could pass its checks; fix what it finds.

### 5. The meta-check
Install the language's meta-check (for C#: `languages/csharp/AdrsAreEnforced/AdrsAreEnforcedTests.cs`, into the existing
test project, with the ADR folder set at its top). Prove it bites: an ADR with Status `Accepted` and no "Enforced by" line
fails it; a line naming a file that does not exist fails it. Where the language has no meta-check template yet, write the
same test in the repository's test framework: read each accepted ADR, take the lines under "## Enforced by" of the form
``- `<kind>`: `<path>` ...``, and fail on no lines, an unknown kind, a missing path, or a `review-only` line with no reason.

### 6. Write it down and report
Update each ADR's "Enforced by" and "Exceptions" (for an ADR a person wrote, propose the change as a diff and apply it
only with a yes). Update `.ai-sop/state.json`: per ADR its `enforcedBy` entries with `provenToBite` dates and its
`exceptions` count, and the new hash of every ADR changed. Add the lines to the instruction file. Then reply:

```markdown
# Decisions enforced
| ADR | Rung | Check | Exceptions | Bite proof |
|---|---|---|---|---|
<one row per ADR; "review-only" rows say why>
**Meta-check:** <the test, and its two bite proofs.>
**Command:** <what runs all of it, locally and in CI.>
**Not enforced, and why:** <each review-only decision.>
```

- [ ] Every accepted ADR has at least one "Enforced by" line, each check proven to bite with the date recorded.
- [ ] The build is green on HEAD with today's breaches in baselines that only shrink; no production code changed.
- [ ] The meta-check is installed and fails on an ADR without enforcement.
- [ ] `.ai-sop/state.json` and the instruction file updated.
