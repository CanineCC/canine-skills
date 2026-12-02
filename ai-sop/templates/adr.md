# <NNNN>. <The decision, as one sentence a check could decide>

Status: <Accepted | Proposed | Superseded by NNNN>
Origin: <discovered | target | standard | adopted>
Date: <YYYY-MM-DD>

## Context

<What forces this decision, with evidence from this repository: counts ("41 of 43 handlers already do this"), files,
commits that fixed what breaking it caused. No general advice: only what this code shows.>

## Decision

<The rule, stated so a check can decide it: what must not use what, what must always hold, where something lives.
One decision per ADR.>

## Consequences

<What gets easier, what gets harder, what it costs to keep. For a target decision: what the code that breaks it today
must change, and roughly how much.>

## Enforced by

<One line per check, the strongest first. Keep only the kinds that apply; the meta-check reads these lines, so keep their
shape: a kind in backticks, a colon, the file or setting in backticks, then free text.>

- `compile`: `<project file or type>` <what makes a breach not compile>
- `analyzer`: `<rules file or analyzer>` <rule id and line>
- `architecture-test`: `<test file>` <test name>
- `behaviour-test`: `<test file>` <test name>
- `review-only`: <why no check can decide it, and what a reviewer looks for>

## Exceptions

<Today's known breaches and where they are listed (the exceptions file, the baseline), with the count. Or "None".
The list may only shrink.>
