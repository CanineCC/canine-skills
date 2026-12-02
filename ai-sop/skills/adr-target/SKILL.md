---
name: adr-target
description: "Writes ADRs for the architecture choices a codebase should have made but did not, each backed by evidence from the code and its history (the same kind of bug fixed again and again, logic copied, a layer leaking, a split way of doing one thing), with today's breaches listed so they can only shrink while the code moves toward the decision. Use when someone takes over a codebase of doubtful quality and wants the right decisions written down, asks what should have been done differently, wants a direction for a clean-up that the build can hold, or after adr-discover found splits to settle."
---

# Write down the decisions the code should have followed

Some of a codebase's trouble comes from a decision nobody made: data access done three ways, the domain calling HTTP, time
read from the system clock in forty places. This skill finds the few decisions whose absence costs the most, writes each as
an ADR from `templates/adr.md` at the plugin root (two levels above this file) with the evidence, and lists today's breaches
as exceptions, so `adr-enforce` can make the decision a check that holds today and stops it getting worse.

## Words
- **target decision**: a rule the code does not keep yet, chosen because breaking it has cost something visible here.
- **cost evidence**: repeated fixes of the same kind (`git log --grep`), files that keep changing together, logic copied
  across files, a split (two or three ways of doing one thing), a layer that leaks.
- **exception**: a place that breaks the decision today, listed by name. The list may only shrink.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **Evidence of cost, not taste.** A target decision rests on what breaking it has cost in this repository, with the
  commits and files. "Best practice" with no cost here is not a reason. Three to seven decisions, the costliest first.
- **Choose the decision the code is closest to.** In a split, the target is usually the way most of the code already
  works, or the way the latest code works. A decision no code follows yet needs a strong reason and the person's yes.
- **Enforceable from day one.** Each decision is written so a check can decide it, and its breaches today are listed so
  the check is green today and fails on the next breach. Never a decision that would need the code fixed before it can be
  enforced.
- **The person decides.** Target decisions change direction. Write them with Status `Proposed`, show them, and set
  `Accepted` only for the ones the person accepts. Collect the questions into one message.
- **Existing ADRs win.** A target that contradicts an existing ADR is a proposal to supersede it, shown as a diff, never a
  silent rewrite.
- **Do not commit unless asked.**

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 5 in order.

### 1. What is decided already
Read `.ai-sop/state.json` and the ADR folder: what `adr-discover` wrote, adopted, and handed over as splits.

### 2. Where the code hurts
In one call:
```
echo '== repeated fixes'; git log --no-merges -i -E --grep='fix|bug|regress|revert' --format='%s' --since=18.months | tr 'A-Z' 'a-z' | grep -oE '[a-z]{4,}' | sort | uniq -c | sort -rn | head -40
echo '== hot files'; git log --no-merges --format= --name-only --since=12.months | grep -v '^$' | sort | uniq -c | sort -rn | head -25
echo '== fixes per file'; git log --no-merges -i -E --grep='fix|bug' --format= --name-only --since=18.months | grep -v '^$' | sort | uniq -c | sort -rn | head -25
```
Then, per hot area, the kind of fix (read three of its fix commits with `git show --stat` and the message), and probes for
the usual missing decisions: data access done more than one way, outward dependencies from inner code, the system clock or
randomness called directly in logic, configuration read in many places, errors swallowed, the same validation or mapping
copied (`git grep -nF` a distinctive line). `improve-architecture` finds the structural ones; use its findings when it has run.

### 3. Choose the decisions
For each candidate: the cost evidence (commits, files, counts), the decision the code is closest to, today's breaches
(every file or dependency that breaks it), and what moving the code costs. Keep the three to seven with the most cost.

### 4. Write the ADRs
From `templates/adr.md`: Status `Proposed`, Origin `target`, the Context with the cost evidence, the Decision as a
checkable rule, the Consequences with the migration cost, and every breach today under Exceptions. "Enforced by":
``- `review-only`: not yet enforced; see adr-enforce``.

Show the person the list (one line each: the decision, its cost evidence, its breach count) and ask which to accept. Set
`Accepted` on those; leave the rest `Proposed` and say so.

### 5. Record and report
Add each ADR to `.ai-sop/state.json` (origin `target`, hash, exceptions count). Reply with one line per decision (number,
decision, cost evidence, breaches today, accepted or not) and the order in which the exceptions are best paid down.

- [ ] Every target decision cites commits or counts from this repository.
- [ ] Every decision is checkable, with today's breaches listed.
- [ ] Only decisions the person accepted are `Accepted`.
- [ ] `.ai-sop/state.json` lists every ADR written.
