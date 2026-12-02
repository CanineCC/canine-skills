---
name: ai-sop
description: "Sets a repository up for AI agents to work in at the autonomy level its owner chooses, up to Level 4 (Approver: the agent works on its own and the person approves only at set points), and brings an earlier setup up to date. Finds where the repository stands today, asks which level the project should run at and checks that it can be reached, then closes the gaps in order: architecture decisions found and written as ADRs, ADRs for the choices that should have been made, every ADR enforced by a compile error or a test and proven to bite, test-first and specification by example as standing orders, UI checked in a real browser, and for Level 4 a hidden control and written approval points. Use when someone wants their AI to work more on its own safely, asks how to set up a codebase for AI agents, wants ADRs written or enforced, wants a standard way of working for their AI, mentions autonomy levels, or asks to update or re-check an earlier ai-sop setup."
---

# A standard operating procedure for AI agents in this repository

The person gets a repository their AI can work in at the level of autonomy they chose, with the evidence that it is safe
to: decisions written down, each one enforced by the build, the way of working written as standing orders the AI follows,
and at Level 4 a measurement that accepts or rejects a change without a person reading it. Run again later, the same skill
re-checks all of it and applies what has improved in this plugin since.

Read `levels.md` (what each level means and needs) and `state.md` (the state file) in this skill's folder before step 1.
The language files are in the `languages/` folder at the root of this plugin, two levels above this file.

## Words
- **kind of work**: a recurring class of change ("dependency updates", "a new endpoint", "a fix to a report"). Autonomy is
  chosen per kind of work; `default` covers the rest.
- **ADR**: an architecture decision record: one decision, why, and what enforces it.
- **enforcement**: what makes a breach of an ADR fail the build. **bites**: a planted violation fails it, and removing the
  violation passes.
- **control**: cases with a known right answer and cases where the right action is nothing, hidden from the agent doing
  the work, run by a gate that compares before and after.
- **standing orders**: the rules the repository's AI follows on every task, written in its instruction file between
  `<!-- ai-sop:begin -->` and `<!-- ai-sop:end -->`.

## Rules
- **Few, batched calls.** Every turn re-reads the whole conversation, so the number of calls drives time and cost. Run all
  of a step's shell commands in one call (`;`-separated, each preceded by an `echo '== <what>'` header), open several files in
  one call, and never re-read what you already have.
- **The code says what is; the person says what should be.** Take everything the repository can tell (stack, layers,
  coupling, tests, CI, history) from the repository. Ask the person only what it cannot: what the project is for and how
  long it will live, the target level, what must never happen without them (actions that cannot be undone), and who
  approves. Ask in one message, with your recommendation first and the reason for it.
- **Never round a level up.** The current level is the highest whose whole checklist holds. A target that cannot be
  reached is said plainly, with what is missing, and the work stops at the level that can be reached.
- **Never overwrite what a person wrote.** An ADR, test or instruction a person wrote is adopted as it is. A change to it is
  proposed as a diff and made only with a yes. The plugin's own block in the instruction file is the only text it replaces.
- **Existing conventions win** when they are consistent. A standard (a test layout, a tool) is offered only where the
  repository has none, or where what it has contradicts itself.
- **Proven, not claimed.** Every enforcement and every control is shown to reject a planted violation before it is
  counted. A check that has never failed is not a check yet.
- **Do not commit unless asked.** Leave the changes in the working tree, listed in the report.

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 8 in order.

### 1. Where the repository starts
Run the checks in `levels.md` ("How to check the current level") in one call, and read `.ai-sop/state.json` if it exists.
Decide the starting point (`state.md`, "Three starting points"): fresh, adopt, or rerun.

**A build or test run red before you start** is reported first, with its cause. Never make it green by lowering a gate
for a whole class (all warnings, all advisories, a rule or an analyzer switched off): exempt only the named item failing
today (the one advisory, the one rule instance, the one test), with its reason, so a new one still fails. The exemption is
a question for the person, listed in the report; the language file says how for its tools.

**On a rerun**, before anything else:
1. Read `UPGRADES.md` at the plugin root and list every entry above the recorded `pluginVersion`.
2. For each language in `languages`, compare the recorded version with the language file's `Version:` line.
3. For each ADR, compare `git hash-object <path>` with the recorded `hash`: a difference means a person edited it.
4. Re-run every recorded enforcement and control, and re-prove that each still bites (the bite proof in `adr-enforce`).
5. Count each ADR's known exceptions now against the recorded count.

### 2. The current level
Hold the repository against each checklist in `levels.md`, Level 1 upwards. Write down the current level and, per item of
the next two levels, held or missing with the evidence (the file, the command, or its absence).

### 3. The target level
Ask the person, in one message:
- what the project is for, who works on it, and how long it will live;
- which kinds of work recur;
- what must never happen without them (production data, payments, publishing, deleting);
- which level they want, by default and for any kind of work they name.

Recommend a level with the reason. Level 3 suits most maintained products. Level 4 suits a kind of work that recurs and
whose result can be measured by a control. Level 1 or 2 suits a prototype, a spike, or code that will be retired.
On a rerun, show the recorded targets and ask only whether they still hold.

### 4. Can the target be reached?
For each kind of work at Level 4, check that a control can exist:
- Is there a known right answer to measure against (tests someone else wrote, recorded outcomes, a reference
  implementation, seeded faults)?
- Is there somewhere the working agent cannot read (a separate repository, CI-only storage, a protected branch the agent's
  credentials cannot reach)?
- Can someone other than the working agent write the cases (the person, or a separate session that never sees the change)?

Any "no" keeps that kind of work at Level 3 for now: say which answer is missing and what would change it.

### 5. The gap list
List what is missing for each target, in this order, each with the skill that closes it:

| Gap | Skill |
|---|---|
| Good decisions the code already follows are not written down | `adr-discover` |
| Choices that should have been made are not written down | `adr-target` |
| An ADR has no enforcement, or its enforcement was never proven to bite | `adr-enforce` (module boundaries through `lock-boundaries`) |
| No convention for features as rules with examples | `spec-by-example` (it also offers the standard test-layout ADR) |
| Changes are not built test-first | `test-first` (standing order below) |
| A kind of work at Level 4 has no control | `build-control` |
| Approval points are not written down | `approval-points` |

On a rerun, the gap list also holds: the UPGRADES.md entries to apply, newer language files, edited ADRs (as proposed
diffs), enforcements that no longer bite, and exception counts that grew.

Show the list to the person and say what you will do now and in what order. Then do it.

### 6. Close the gaps
Work the list top to bottom, following each skill's own workflow. The language file for each language in the repository
says which tools give the strongest enforcement, which test framework to use where none exists, and how examples map onto
tests. For a language with no language file, follow the same sections with that ecosystem's tools: the strongest rung
that holds, an architecture rule and the two meta-checks as tests in its own framework, a check per exemption, and the
same self-proof (plant each breach, see it fail naming the decision). Run every exemption mechanism you pick: a stale
exemption must fail the build, and where the tool only warns, add a list the build checks. Say in the report that the
language has no language file and which tools you chose. Where a skill needs a decision only the person can make, collect
those questions and ask them together.

### 7. The standing orders
Write or replace the block between the markers in the instruction file the repository's AI reads (`CLAUDE.md`, else
`AGENTS.md`; create `AGENTS.md` if neither exists). Write only what the chosen level needs:

```markdown
<!-- ai-sop:begin -->
## How work is done here
- Architecture decisions are in <adr folder>. Each names what enforces it. Never add an exception to make a check pass:
  fix the code, or ask.
- Every change is built test-first: a failing test, seen failing for the right reason, then the least code that passes.
- A new feature starts as rules with examples (Given/When/Then, each with an id) and open questions in <spec folder>.
  The questions are answered before code; every example becomes a test.
- A change that touches UI is done only when <browser test command> passes and its screenshot has been looked at.
- <Level 4 only> These kinds of work are accepted by their control, not by review: <kinds>. Stop and ask before: <approval points>.
<!-- ai-sop:end -->
```

Keep the person's own text outside the markers untouched.

### 8. Record and report
Write `.ai-sop/state.json` (`state.md`) with this plugin's version, the targets, the languages and their file versions,
every ADR with its hash, enforcements and bite dates, the standards taken, the controls and the instruction file.

Then reply:

```markdown
# AI setup: Level <current> → Level <reached> (target <target>)
**Result:** <one sentence: what the AI may now do on its own, and on what evidence.>
## Decisions
<One line per ADR: its title, origin, and what enforces it (or "review only").>
## Proven
<Each enforcement and control with its bite proof: the planted violation and the failure it caused.>
## Standing orders
<The instruction file and what its block now says, in one line each.>
## Not reached, and why
<Each target not reached: the missing piece and what would change it.>
## For the person
<Decisions taken on their behalf, questions still open, ADR changes proposed as diffs.>
```

Plain words, no talk about this session's tools.

- [ ] The starting point was decided from the repository and the state file; on a rerun every UPGRADES.md entry above the
  recorded version was applied or reported.
- [ ] The current level was not rounded up; every target either reached or reported with what is missing.
- [ ] Every enforcement and control counted was seen rejecting a planted violation.
- [ ] Nothing a person wrote was overwritten; only the plugin's own block in the instruction file was replaced.
- [ ] `.ai-sop/state.json` records what was done.
