---
name: approval-points
description: "Writes down, and enforces where the tools allow, the few points where an AI agent working on its own must stop and get a person's approval: actions that cannot be undone (production data, payments, publishing, deleting), changes to the measurement that judges its work (controls, exceptions lists, the decisions themselves), and any work no control covers. Puts them in the instruction file the AI reads, guards the files behind them with a hook that refuses the agent's edits, and with code owners on a protected branch. Use when someone sets up an AI to work at Level 4, asks what an autonomous agent must never do alone, wants guard rails or human-in-the-loop points, or wants to stop an AI from editing its own checks."
---

# Write down where the agent stops and asks

At Level 4 the person is not in every change, so the few places they must be in have to be exact. This skill lists them,
writes them as standing orders the agent reads, and makes the ones that are files hard to cross: a hook that refuses the
agent's edits to them (`templates/approval/protect_paths.py` at the plugin root, two levels above this file) and code
owners on a protected branch, which hold for every route.

## Words
- **approval point**: an action or a file change the agent must not make on its own. It stops, says what it wants to do
  and why, and the person does it or approves it.
- **protected path**: a file or folder behind an approval point, listed in `.ai-sop/protected-paths.txt`.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **Few and exact.** An approval point names the action or the path, never "anything important". Too many and the person
  approves without reading; too vague and the agent decides what counts.
- **Always these three kinds.** Actions that cannot be undone or reach outside (production data and deploys, payments,
  sending, publishing, deleting history); changes to what judges the agent's work (controls and their locks, exceptions
  lists and baselines, ADRs, the checks' own configuration, CI's required checks); work at a level the target does not
  allow (a kind of work with no control).
- **The strongest guard that applies.** The platform's protection (code owners plus a protected branch with required
  review for those paths) holds for every route, including a shell command. The hook guards the agent's file tools early,
  with the reason. The standing order tells the agent why. Use all three where they apply; say which are missing.
- **Never remove a guard to get work done.** Changing this list is itself an approval point.
- **Do not commit unless asked.**

## Workflow
Tick off steps 1 to 5 in order.

### 1. The points
Read `.ai-sop/state.json` (targets, controls, ADRs) and the instruction file. List, with the person:
- the irreversible and outward actions in this repository (deploy scripts, migrations against shared databases, release
  and publish commands, anything holding production credentials): `git ls-files | grep -iE 'deploy|migrat|release|publish|prod'`;
- the files that judge the agent's work: `controls/*.lock`, the exceptions and baseline files, the ADR folder, the
  architecture rules, the CI files that make checks required, `.ai-sop/` itself;
- the kinds of work below Level 4 (from `targets`): for those, the person approves the change itself.
Ask the person to confirm or add, in one message.

### 2. The standing order
In the instruction file's ai-sop block (between `<!-- ai-sop:begin -->` and `<!-- ai-sop:end -->`), write the approval
points as a short list: "Stop and ask before: …", one line each, and "Never change these yourself: …" with the paths.

### 3. The hook
Copy `templates/approval/protect_paths.py` to `.ai-sop/protect_paths.py`, write the protected paths to
`.ai-sop/protected-paths.txt` (one pattern per line; a folder ends in `/`; include `.ai-sop/protected-paths.txt` itself),
and wire it as a PreToolUse hook in `.claude/settings.json` (the snippet is at the top of the script). For another AI tool,
use its equivalent pre-edit hook if it has one, and say if it has none.

### 4. Code owners and the protected branch
Add the protected paths to `CODEOWNERS` (or the platform's equivalent) with the person as owner, and tell the person the
branch protection settings to turn on: required review from code owners, and the control's gate as a required check. These
are settings the person changes on the platform; list them, do not claim them.

### 5. Prove and record
Prove the hook bites: ask the agent's file tool to edit one protected path (refused, with the reason) and one ordinary
file (allowed). Record in `.ai-sop/state.json` (`approvalPoints`: the instruction file; the protected-paths file; which
guards are in place and which the person still has to turn on). Reply with the list of points, the guards per point, and
the settings left for the person.

- [ ] Every approval point names an action or a path.
- [ ] The standing order lists them; the hook refuses an edit to a protected path, proven.
- [ ] Code owners cover the protected paths; the platform settings left for the person are listed, not claimed.
- [ ] `.ai-sop/state.json` records the points and the guards.
