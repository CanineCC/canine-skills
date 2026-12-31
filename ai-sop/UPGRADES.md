# What a rerun applies, per plugin version

A repository records the plugin version it was last brought up to (`.ai-sop/state.json`, `pluginVersion`). A rerun reads
every entry above that version, oldest first, and applies it. Each entry says what changed and what a rerun does about it.
Every version of this plugin has an entry here, even when a rerun has nothing to do.

## 0.15.2

The tests of the C# architecture analyzer (`languages/csharp/Architecture.Analyzers.Tests`) use xUnit v3 (`xunit.v3.mtp-off` 4.0.4,
`xunit.runner.visualstudio` 4.0.2, `<OutputType>Exe</OutputType>`): the publisher has deprecated `xunit` 2. A rerun in a C#
repository: copy the test project's csproj over the one it has. The repository's own test projects stay on the xUnit they use.

## 0.15.1

The approval-point hook (`templates/approval/protect_paths.py`) no longer opens every approval point when it cannot read
`.ai-sop/protected-paths.txt` (unreadable, or not UTF-8): it refuses the edit and says the file needs fixing first. Before,
any error inside it let the edit through silently. A rerun: copy the template over `.ai-sop/protect_paths.py` (the wiring in
`.claude/settings.json` is unchanged).

The Rust spec check (`languages/rust/specs/specs_match_their_examples.rs`) fails when it cannot read the spec folder, instead of
passing with no specs read; a missing folder still means no specs. A rerun in a Rust repository: copy it over the test of that name.

## 0.15.0

Language files for Ruby, PHP, Erlang and Elixir, completing the fifteen: C#, TypeScript and JavaScript, Python, Java, Go,
Kotlin, Scala, Rust, Ruby, PHP, Swift, Dart, Elixir and Erlang. Each picks tools whose exemptions fail when they go stale,
or adds a list the build checks where they do not (Erlang's compiler, Dialyzer, xref and Elvis exemptions; Elixir's Credo
disables; Composer's `audit.ignore`; RuboCop's todo file). A language with no file is set up by the same sections and
rules, and the report says so. A rerun: for a repository in one of the new languages, apply its language file as for a
first run; for a language that was set up without a file and now has one, compare what was installed with the file and
propose the differences as a diff.

## 0.14.0

Language files for Kotlin, Scala, Dart (with Flutter) and Swift. Where a compiler or linter cannot fail on an exemption
that is no longer needed, the file adds a list the build checks, so exemptions only shrink: Scala 2.13's WartRemover
`@SuppressWarnings` (`wart-suppressions.txt`) and Swift's `@diagnose` (`diagnose-exemptions.txt`). The specs check in C#
(language file version 6), TypeScript (version 2) and Go (version 2) read a feature folder with a one-letter word wrongly
(`PayInAWeek` as `pay-in-aweek`); it now reads `pay-in-a-week`, and `ImportCSVFile` as `import-csv-file`. A rerun: for a
repository in one of the new languages, apply its language file as for a first run; replace an installed specs check in
C#, TypeScript or Go with the current template and run it; for a Scala 2.13 or Swift repository with existing
suppressions, write the list from today's annotations, each with its reason, as a question for the person.

## 0.13.0

Language files for Python, TypeScript and JavaScript, Java, Go and Rust, each with its architecture rule, ADR meta-check
and specs check as templates. The ADR meta-check reads an ADR's status in any common form (`Status:`, `**Status:**`, a
`## Status` heading, a `| Status | Accepted |` table row, `status:` in front matter) and fails an ADR whose status it
cannot read, where it used to skip it. An adopted ADR keeps its text: its enforcement lines go in the register
`enforced-by.md` in the ADR folder, under `## <its file name>`. A rerun: for a repository in one of the new languages,
apply its language file as for a first run; replace the installed ADR meta-check with the current template; for an adopted
ADR whose enforcement was written into the ADR itself or kept elsewhere, propose moving those lines into the register, as
a diff; then run the meta-check and report every ADR it now reads and fails.

## 0.12.0

A build or test run that is red before the setup is reported with its cause and never made green by lowering a gate for a
whole class (all warnings, all advisories, a rule or analyzer switched off): only the named item failing today is exempted,
with its reason, as a question for the person. The C# file (version 4) says how: `NuGetAuditSuppress` per advisory, never
`NoWarn` or `WarningsNotAsErrors` on NU1901 to NU1904. A rerun: look for a class-wide exemption added by an earlier run
(for C#, NU190x in `NoWarn` or `WarningsNotAsErrors`) and propose replacing it with the named items, as a diff.

## 0.11.0

A split between two patterns (CRUD beside CQRS, for example) is discussed with the person whatever the ratio; the ratio
shapes the recommendation, not whether to ask. adr-discover's report lists every pattern found with its count and every
split raised. A rerun: run the pattern probes again; for an ADR that settled a pattern split as a decision with exceptions
without asking, open the discussion now and propose the result as a diff.

## 0.10.0

A decision about the system (privacy, data access, the schema, the contract) holds in every language the repository uses:
adr-discover probes each part, adr-enforce gives each language its own check or names the part left without one. The
secrets probe also asks whether a token, password or key can be logged or returned. A rerun: for each ADR, check every
language the repository uses and add the missing checks or name the gap; run the new secrets probe.

## 0.9.0

adr-enforce lists every way a rule can be broken (the way today's breaches are written, another API that does the same, the
wiring that applies the rule, a string written differently) and plants each in the bite proof; a check that misses one is
widened, joined by a second check, or its gap named. A judge who did not write the checks then asks of each ADR whether a
breach could pass. A rerun: re-prove every recorded check against every way of breaking its rule, widen the weak ones, and
record the new bite dates; an ADR a person edited gets the proposed change as a diff.

## 0.8.0

adr-discover probes the architecture patterns in `patterns.md`: domain-driven design (bounded contexts, aggregates, value
objects, domain events against integration events), vertical slices, event sourcing, event-driven messaging, CQRS, CRUD,
view models and read models, layered or hexagonal. Each pattern present gets its decisions as ADRs, each naming its check.
Two patterns that answer the same question differently in one part of the code (CRUD beside CQRS, for example) start a
discussion with the person, one at a time, instead of being decided silently. A rerun: run the pattern probes; offer the
ADRs for each pattern present that has none yet, and open the discussion for each split found; ADRs already written are
left as they are.

## 0.7.0

adr-discover writes the command behind every count and reruns them before it reports, and probes four more kinds of
decision: who owns the schema, the public contract, data leaving the system (privacy and authorisation filters) and secrets
and configuration. A rerun: rerun the counts in the discovered ADRs and propose a diff for any that differ (never overwrite
an ADR a person edited); run the four new probes and offer an ADR for each decision the code keeps.

## 0.6.0

test-first, lock-boundaries, improve-architecture and review-change now live in this plugin. test-first gained the outer
loop (a feature's spec examples first, each as a scenario seen red) and a real browser run for UI, and takes the language
file's test framework where a repository has none. A rerun: nothing to change in the repository; the standing orders block
gains the browser line if the repository has UI and it is missing.

## 0.5.0

Level 4: build-control (the gate, `templates/control/gate.py`, fails closed on a broken noise case, a recall case lost, a
missing or skipped case, an unreadable run or an unregistered control) and approval-points (the standing order, the
PreToolUse hook `templates/approval/protect_paths.py`, code owners). A rerun: for every kind of work recorded at Level 4,
replace an older copy of `controls/gate.py` with this one and re-prove it rejects a planted bad change; install the hook
and `.ai-sop/protected-paths.txt` where approval points were written as text only, and prove the hook refuses an edit.

## 0.4.0

spec-by-example, the spec template (`templates/spec.md`) and the first standard decision, `test-layout` version 1
(`templates/standard-adrs/test-layout.md`). C# language file version 3: the `[Example]` attribute, the layout analyzer
(ARCH101, ARCH102) and the specs meta-check. A rerun: offer the `test-layout` standard where the repository has no
consistent layout (never forced; an existing consistent one is adopted), and for C# repositories that took it, add the
layout analyzer and the specs meta-check, each proven to bite.

## 0.3.0

The ADR skills (adr-discover, adr-target, adr-enforce), one ADR template (`templates/adr.md`) whose "Enforced by" lines a
check can read, and the C# meta-check (C# language file version 2). A rerun: bring every ADR the plugin wrote to the
template's sections (propose a diff for one a person edited), give every accepted ADR at least one "Enforced by" line in
the template's form, and install the meta-check for each language that has one; prove it bites.

## 0.2.0

The C# language file (version 1) and the architecture analyzer template: "this part must not use that" as a compile error.
A rerun on a C# repository: for each ADR enforced only by an architecture test or "review only" whose rule is "a folder or
namespace must not use a namespace or type", offer to move it to the analyzer (a compile error is stronger), with its
baseline made from the build output and its bite proved.

## 0.1.0

First version. Nothing to upgrade from.
