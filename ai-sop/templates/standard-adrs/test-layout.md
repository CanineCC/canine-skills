# <NNNN>. Tests are organised one way: specs by feature, unit tests by the code they test

Standard: test-layout, version 1
Status: Proposed
Origin: standard
Date: <YYYY-MM-DD>

## Context

With no test framework of their own, plain tests in the project's own framework stand in for one, so the layout is the
framework: if it is not written down and checked, every feature and every agent invents its own. An AI writing tests in
a repository with no fixed layout scatters them, names them after the code instead of the behaviour, and leaves no way to
tell which example of a spec a test proves. <What this repository has today: test projects or folders, naming, counts.>

## Decision

**Specs (behaviour, specification by example).**
- One specs project or folder for the system (<name>). It reaches the system only through its public entry (API,
  application layer, UI), never its internals or its database.
- A **feature** is a folder. Its spec is `docs/specs/<feature-in-kebab-case>.md` (`OrderCancellation/` belongs to
  `order-cancellation.md`).
- A **rule** may be a sub-folder when a feature has several.
- A **background** (the shared Given) is a class (or the language's grouping), named as the situation:
  `A_paid_unshipped_order`. Its setup runs before each scenario.
- A **scenario** is a test, named as what happens: `When_cancelled_it_is_refunded_in_full`. A scenario outline is a
  parameterised test.
- Every scenario carries the **example id** it proves (`ORD-1`), from the spec. One example, one scenario.
- A spec is `Draft` while it has open questions, and nothing is built for it; `Agreed` when every question is answered,
  and from then on every example has its scenario.
- Browser scenarios live in their own project or folder with the same feature folders, so a feature traces across both.

**Unit tests (test-first, at the code's seams).**
- One test project or folder per production project or package, its folders mirroring the production folders.
- One test class (or file) per unit under test, named `<Unit>Tests`; test names are sentences about behaviour.

Two styles in total: scenarios for behaviour, unit tests for units. No third.

## Consequences

Anyone, person or AI, finds a feature's spec, its scenarios and the code's tests without searching, and "done" is
checkable: every agreed example has its scenario. Writing a spec first takes a little time before code; a question found
in a spec costs less than one found in review. Existing tests are moved into the layout only when touched.

## Enforced by

<Per language, from the language file's "Specification by example" section. For C#:>
- `compile`: `<Specs project file>` references only the public entry, so a scenario cannot reach internals
- `analyzer`: `tools/Architecture.Analyzers/SpecsLayoutAnalyzer.cs` ARCH101 a scenario without an example id, ARCH102 a scenario outside a feature folder
- `behaviour-test`: `<Specs project>/SpecsMatchTheirExamplesTests.cs` every agreed example has one scenario, every scenario an example, no scenario while questions are open
- `architecture-test`: `<architecture test file>` test projects mirror production projects and are named `<Project>.Tests`

## Exceptions

<Existing tests outside the layout, listed by folder, moved when touched. Or "None".>
