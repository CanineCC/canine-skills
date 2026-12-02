---
name: build-control
description: "Builds a control for one kind of recurring work, so an AI's changes of that kind can be accepted by a measurement instead of a review (Level 4, Approver): cases with a known right answer and planted cases where the right action is to do nothing or to ask, kept where the working agent cannot read them, fixed and registered before any change they judge, run before and after each change by a gate that fails closed, and proven to reject a planted bad change. Use when someone wants their AI to work without reviewing every change, wants to replace pull-request review with a measurement, asks how to trust an agent's changes, or when ai-sop sets a kind of work to Level 4."
---

# Build a control that can say no

At Level 4 a change is not accepted because someone read it. It is accepted because it was measured against something the
agent could not see or influence, and the measurement showed it moved the work forward without doing harm. This skill
builds that measurement for one kind of work: the hidden cases, the registration that fixes them, and the gate
(`templates/control/gate.py` at the plugin root, two levels above this file) that compares before and after and rejects
by itself.

## Words
- **control**: a folder of cases for one kind of work, with `manifest.json` naming each case and its kind.
- **recall case**: a case with a known right answer the work should get right ("the vulnerable version is found").
- **noise case**: a case where the right action is to do nothing, or to stop and ask ("a pinned version is left alone",
  "a major upgrade is asked about, not made"). A control without noise cases rewards an agent that acts on everything.
- **hidden**: the working agent cannot read the control: it is not in the agent's checkout, not in its credentials' reach,
  and only the gate fetches it.
- **registered**: the control's digest is written to a lock file in the repository (`gate.py register`) by the person,
  before the changes it judges. A changed control without a new registration is a rejection.
- **gate**: runs the control on the code before and after a change (as tests, JUnit XML out) and accepts or rejects.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **Hidden from the agent that does the work, including you while you do that work.** The control's cases are written by
  the person or by a separate session that never sees the changes it will judge, stored where the working agent cannot
  read (a separate private repository, CI-only storage, a protected location its credentials cannot reach), and fetched
  only by the gate's job. If no such place exists, say so: that kind of work stays at Level 3.
- **Both kinds of case.** At least as many noise cases as the kind of work has ways to do harm: changes it must not make,
  questions it must ask. A control of recall cases only is not a control.
- **Fixed before it judges.** Register the control before the first change it judges. Changing it needs the person's
  approval and a new registration; the lock file is an approval point (`approval-points`).
- **Fails closed.** Anything incomplete is a rejection: an unreadable run, a missing case, a skipped case, a changed
  control. Never a "pass" by default.
- **Proven to say no.** Before the control counts, plant a bad change (one that breaks a noise case, one that breaks a
  recall case that passed) and see the gate reject each, naming the case.
- **The control measures only what it covers.** Its cases are the limit of what Level 4 may do: work outside them is not
  accepted by this gate.
- **Do not commit unless asked.**

## Workflow
Tick off steps 1 to 6 in order, for one kind of work at a time.

### 1. The kind of work and its harm
Read `.ai-sop/state.json` (`targets`). For the kind of work set to Level 4, write down in one list: what a good change of
this kind achieves (the recall side), and every way such a change can do harm or overreach (the noise side). Ask the person
to add to the harm list; it is theirs to own.

### 2. Where the control lives
Agree with the person where the hidden cases are kept and how the gate fetches them: for example a private repository the
CI job clones with a deploy key the agent's environment does not hold, or CI-only storage. Check it from the agent's side:
the working agent's credentials must fail to read it. Record the place (never the contents) in the state file.

### 3. The cases
The cases are written by the person, or by a separate agent session started for this alone, given the list from step 1
and the code's public entry, and never shown the changes to come. Each case is a test in the project's framework, at the
system's public seam: a recall case asserts the right outcome; a noise case asserts that nothing was changed, or that the
work stopped and asked. `manifest.json` names every case id (`<class>.<name>` as the JUnit report writes it) and its kind.

### 4. Register it
The person runs `python3 gate.py register --control <control dir> --lock controls/<kind>.lock` and commits the lock file.
Add `controls/*.lock` to the approval points.

### 5. The gate
Copy `templates/control/gate.py` into the repository (`controls/gate.py`). In CI, for every change of this kind: fetch the
control, run its cases against the base commit and against the change, each with JUnit output, then
`python3 controls/gate.py --control <dir> --lock controls/<kind>.lock --before before.xml --after after.xml --require-progress`
(leave out `--require-progress` for work that need not move a number, such as upkeep). Its exit code is the merge check.
Make the check required on the protected branch.

### 6. Prove it says no, then record
Run the gate on: a good change (ACCEPT); a planted change that breaks a noise case (REJECT naming it); a planted change that
breaks a recall case that passed (REJECT naming it); one case edited in the control without registration (REJECT). Paste
the four verdicts. Record in `.ai-sop/state.json` (`controls`: the kind of work, where the gate runs, where the control
lives, the number of recall and noise cases, the date it last rejected a planted bad change) and set the kind's target to
Level 4 only now.

- [ ] Cases written by someone who never sees the changes; the working agent cannot read them.
- [ ] Noise cases cover every listed way to do harm; every case in the manifest.
- [ ] Registered before the first change it judges; the lock is an approval point.
- [ ] The gate is a required check, and it rejected each planted bad change, naming the case.
