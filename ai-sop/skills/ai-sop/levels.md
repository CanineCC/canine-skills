# The autonomy levels, for a software repository

The five levels describe the role the person plays while an AI agent works (after the levels of autonomy for AI agents
described by researchers at the University of Washington: the person as operator, collaborator, consultant, approver or
observer). Autonomy is a design choice, not a capability: an agent that could do more is still held at the level the
evidence supports. This file says, for a code repository, what each level means, what it needs, and how to check it from
the repository.

The levels build on each other: a level's checklist includes every checklist below it.

Autonomy is set **per kind of work**, not per repository. "Dependency updates", "a new endpoint behind an existing API",
"a precision fix to a rule" are kinds of work. One kind can run at Level 4 while another, with no control yet, stays at 3.

## Level 1: Operator

The person does the work; the agent answers questions and writes what it is asked to write, one piece at a time. Every
line the agent writes is read before it is used.

Fits: a spike, a prototype that will be thrown away, a codebase nobody will maintain.

- [ ] The repository builds with one documented command.
- [ ] An instruction file for agents exists (`CLAUDE.md` or `AGENTS.md`) saying how to build and run it.

## Level 2: Collaborator

The person and the agent plan and do the work together; either can take over. The person reviews every change before it
is merged.

Fits: a small team, a codebase in active change, little automated testing yet.

- [ ] Tests exist and run with one documented command, locally and in CI.
- [ ] The instruction file says how to run the tests and what "done" means.
- [ ] The main architecture choices are written down (ADRs or an architecture section), so the agent and the person work
      from the same picture.

## Level 3: Consultant

The agent leads the work. It consults the person for decisions and preferences it cannot take from the repository, and
the person reviews the outcome (a pull request, a demo), not every step.

Fits: most maintained products. This is the level to aim for when Level 4's control cannot be built.

- [ ] Every architecture decision that matters is an ADR, and every ADR names what enforces it.
- [ ] Each ADR is enforced as strongly as the language allows: a compile error first, then an analyzer set to error, then an
      architecture test, then a behaviour test. An ADR nothing can check says "review only", honestly.
- [ ] Every enforcement has been proven to bite: a planted violation fails the build, and removing it passes.
- [ ] A meta-check fails when an ADR names no enforcement, or names one that does not exist.
- [ ] Rules the code breaks today are listed as known exceptions that can only shrink; a new breach fails.
- [ ] Standing order in the instruction file: red-green test-first for every change.
- [ ] Standing order: a new feature starts as rules with examples (Given/When/Then, each with an id) and open questions,
      answered before code; every example becomes a test.
- [ ] Standing order: a change that touches UI is not done until a real browser run (Playwright) passes and its screenshot
      has been looked at.
- [ ] CI runs all of the above on every change and blocks a merge when it is red.

## Level 4: Approver

The agent works on its own. The person is involved only at the approval points written down in the repository: actions
that cannot be undone, changes to the control itself, and work no control covers. Routine changes are accepted by a
measurement, not by a review.

Fits: a kind of work that recurs, where a wrong change can be detected by a control before it lands.

- [ ] Everything in Level 3.
- [ ] For each kind of work run at Level 4, a **control**: cases with a known right answer (known recall), and cases where
      the right action is to do nothing or to ask (planted noise).
- [ ] The control is **hidden** from the agent doing the work: kept where that agent cannot read it, written by someone
      or a session that never sees the change, and run only by the gate.
- [ ] The control is **fixed before** the change it measures; changing it afterwards needs the person's approval.
- [ ] The gate compares before and after on the same control and **fails closed**: a change that does not move the work
      forward, or breaks a planted-noise case, is rejected without a person.
- [ ] The gate has been proven to reject: a planted bad change was refused.
- [ ] The approval points are written in the instruction file, and the agent stops and asks at each of them.

## Level 5: Observer (out of scope)

At Level 5 the person only watches and can stop the agent. This plugin stops at Level 4: a control measures only what it
covers, so its coverage is the ceiling on autonomy, and someone must still approve changes to the control and actions
that cannot be undone. A setup that claims Level 5 has usually stopped measuring where it stopped looking.

## How to check the current level from the repository

Run these in one call and read them against the checklists above:

```
echo '== instruction files'; ls CLAUDE.md AGENTS.md .github/copilot-instructions.md 2>/dev/null
echo '== build and test'; ls Makefile package.json pyproject.toml *.sln *.slnx pom.xml build.gradle* go.mod Cargo.toml mix.exs 2>/dev/null
echo '== CI'; ls .github/workflows/ .gitlab-ci.yml azure-pipelines.yml Jenkinsfile 2>/dev/null
echo '== ADRs'; git ls-files | grep -iE '(^|/)(adr|decisions?)/' | head -30
echo '== architecture checks'; git ls-files | grep -iE 'archtest|architecture.*test|\.dependency-cruiser|importlinter|deptrac|depguard|analyzer' | head -20
echo '== tests'; git ls-files | grep -ciE '(test|spec)'
echo '== specs'; git ls-files | grep -iE '(^|/)specs?/.*\.md$' | head
echo '== browser tests'; git ls-files | grep -iE 'playwright|e2e' | head
echo '== state'; cat .ai-sop/state.json 2>/dev/null
```

The current level is the highest whose whole checklist holds. Name what holds and what is missing; do not round up.
