---
name: adr-discover
description: "Finds the architecture decisions a codebase already follows consistently and writes each one down as an ADR with its evidence, so a person or an AI working in it keeps them: how the layers depend on each other, where things live, how errors, configuration, data access and tests are done. Records only what the code shows, asks about what it cannot tell, and adopts existing ADRs as they are. Use when someone wants the good choices in a codebase written down, wants ADRs for an existing system, takes over a codebase and wants its rules made explicit, or asks what conventions the code follows."
---

# Write down the good decisions the code already follows

A codebase carries decisions nobody wrote down: the domain never touches the database, every handler is one file, errors
are results and not exceptions. An AI that does not know them breaks them in its first change. This skill finds the
decisions the code keeps consistently, writes each as an ADR from `templates/adr.md` at the plugin root (two levels above
this file), with the evidence, and records them in `.ai-sop/state.json` so `adr-enforce` can make each one a check.

## Words
- **decision**: one rule the code keeps: a dependency direction, a place things live, a way something is always done.
- **consistent**: the code keeps it in nearly every case. A rule kept in about nine cases of ten or more is a decision with
  exceptions; one kept in about half is not a decision, it is a split, and it goes to `adr-target`.
- **evidence**: the count of cases that keep it and the cases that do not, with their files, and the command that produced it,
  so anyone can run it again and get the same number.

## Rules
- **Few, batched calls.** Run all of a step's shell commands in one call, each preceded by an `echo '== <what>'` header;
  never re-read what you already have.
- **Only what the code shows.** Every ADR rests on counts from this repository. A decision you would like the code to
  follow but it does not is not discovered: it is a target, for `adr-target`. A guess about why a decision was made is a
  question for the person, not a sentence in the Context.
- **Existing ADRs win.** ADRs that already exist (any folder the repository uses: `docs/adr`, `doc/decisions`,
  `architecture/decisions`) are adopted as they are, recorded with origin `adopted` and their hash. New ADRs go in the
  same folder, numbered after the last one, in the same format when it has one; otherwise from `templates/adr.md`.
- **Decisions that matter.** Write the decisions whose breach would hurt: dependency direction between layers or modules,
  what a part must never use (the database, the network, the clock, a framework), where a kind of thing lives, how errors,
  configuration, data access, time and identity are handled, how tests are organised. Five to fifteen. A naming habit is
  not an ADR unless breaking it would mislead.
- **Every language the repository uses.** A decision about the system (privacy, data access, the schema, the contract)
  holds in every language the repository uses; probe each part, and write which parts the ADR covers.
- **One decision per ADR**, stated so a check could decide it ("Types under `Domain/` use nothing from
  `Infrastructure/`", not "We value clean architecture").
- **Do not commit unless asked.**

## Workflow
Note `git rev-parse --short HEAD`. Tick off steps 1 to 5 in order.

### 1. What is already written
```
echo '== ADR folders'; git ls-files | grep -iE '(^|/)(adr|adrs|decisions?)/' | head -40
echo '== architecture docs'; git ls-files | grep -iE 'architecture|design|conventions|contributing' | head -20
echo '== instruction files'; cat CLAUDE.md AGENTS.md 2>/dev/null | head -80
echo '== architecture checks'; git ls-files | grep -iE 'archtest|architecture.*test|dependency-cruiser|importlinter|deptrac|depguard|BannedSymbols|architecture-rules' | head
echo '== state'; cat .ai-sop/state.json 2>/dev/null
```
Read every existing ADR and architecture document. Each existing ADR is adopted: note its file, its decision, and whatever
already checks it.

### 2. The structure and the habits
In one call: the modules (build units, top-level packages, folders) and who imports whom with counts, as `lock-boundaries`
step 2 does; then, per candidate habit, a count of the cases that keep it and the cases that do not. Typical probes:
- outward dependencies of inner parts: imports of persistence, HTTP, UI or framework namespaces from folders named
  domain, core, model;
- where kinds of things live: `git ls-files | grep -iE 'handler|controller|repository|service|validator' | sed 's|/[^/]*$||'
  | sort | uniq -c | sort -rn | head`;
- how errors are signalled: thrown exceptions against returned results; how time is read (a clock abstraction against the
  system clock called directly); how configuration is read;
- how tests are organised: projects or folders, naming, one class per unit, fixtures;
- who owns the schema: migrations in one place against tables created or altered anywhere else;
- the public contract: what outside callers depend on (an HTTP API and its versions, a published package's public types, a
  wire or file format), where it is defined, and whether changes to it are versioned;
- data leaving the system: where output to users or callers passes a privacy or authorisation filter, and the paths that
  skip it; identity and permission checks, where they happen;
- secrets and configuration: where they are read, any secret or production setting committed to the repository, and
  whether a token, password or key can be logged or returned in output (log calls and serialised types that carry them);
- the architecture patterns in `patterns.md` (beside this file): domain-driven design (bounded contexts, aggregates, value
  objects, domain events against integration events), vertical slices, event sourcing, event-driven messaging, CQRS, CRUD,
  view models and read models, layered or hexagonal. Run each pattern's signals; for a pattern present, count the cases
  that keep and break each decision it lists. Its decisions, with the check each names, are candidate ADRs.
Then the history of decisions: `git log --no-merges -i -E --grep='decid|convention|always|never|move .* to|extract|layer'
--format='%h %ad %s' --date=short -n 30`. A commit that moved code to keep a rule names a decision.

### 3. Decide what is a decision
For each candidate: kept in nearly every case is a decision (its breaches become the ADR's Exceptions, named); kept in about
half goes to `adr-target` as a split to settle;
two patterns that answer the same question differently in the same part of the code (CRUD beside CQRS, event sourcing
beside in-place updates, slices beside shared layers; the list is in `patterns.md`) are a split too: never pick one
silently, whatever the ratio (the nine-in-ten rule above is for habits, not for two patterns). Open a discussion with
the person, one split at a time, as `patterns.md` describes (the evidence for each side,
what each costs here, your recommendation, whether the two can be confined to named modules), and let the answer decide
the ADRs and their checks; a rule existing documents state but the code does not keep is reported (the
document and the code disagree), not silently adopted as true.

### 4. Write the ADRs
From `templates/adr.md`: Status `Accepted`, Origin `discovered`, the Context with the counts, each with the command that produced it, and files, the Decision as a
checkable rule, the Consequences, the Exceptions with their files. Leave "Enforced by" listing what already checks it, or
the single line ``- `review-only`: not yet enforced; see adr-enforce`` for `adr-enforce` to replace.

Collect the questions only the person can answer (why a decision was made, whether a split is deliberate) and ask them in
one message; put the answers in the Context.

Before step 5, rerun every command named in the Contexts and correct any number that differs.

### 5. Record and report
Add every ADR, adopted or new, to `.ai-sop/state.json` (`adrs`: path, origin, `git hash-object` hash, enforcedBy, exceptions;
see the ai-sop skill's `state.md`). Then reply with one line per ADR (number, decision, evidence count, what enforces it
today), the patterns found (each pattern in `patterns.md`: present or not, with its count), every pattern split and the
discussion it opened, the splits handed to `adr-target`, the documents that disagree with the code, and the questions
asked.

- [ ] Every new ADR rests on counts from this repository, each with the command that produced it, rerun before the report;
  none is a wish.
- [ ] Every existing ADR adopted unchanged, with its hash.
- [ ] Every pattern in `patterns.md` probed; each one present has its decisions as ADRs, each naming its check.
- [ ] Splits and disagreements reported, not written as decisions; each pattern split discussed with the person.
- [ ] `.ai-sop/state.json` lists every ADR.
