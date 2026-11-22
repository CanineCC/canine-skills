---
name: improve-architecture
description: "Finds where the structure of a codebase makes change hard and proposes the few improvements worth making, best first: modules that are shallow or tangled, logic copied across the repository, dependency cycles and layers pointing the wrong way, files that always change together without a link in the code, hot spots that are both complex and changed often. Each proposal has its evidence, the change, its size, what gets easier and how to tell it worked. Use when someone asks how to improve the architecture, where the design hurts, what to refactor first, how to make the code easier to change or easier for AI to work in."
---

# Improve the architecture where it hurts

The person gets three to five proposals they can act on, best first, each worth more than it costs. A proposal is about the
structure: where a concept lives, how deep a module is, where the seam sits, what depends on what. It rests on evidence that
the structure hurts now (change keeps landing there, mistakes repeat there, the same logic lives in several places), not on
taste. The aim is code a person or an AI can change in one place, test through one interface, and not break elsewhere.

## Words
- **module**: anything with an interface and an implementation (function, class, package, folder). **interface**: everything
  a caller must know to use it (signature, invariants, order, errors, config). **deep**: much behaviour behind a small
  interface; **shallow**: the interface is nearly as complex as what it hides. **seam**: where an interface lives, where
  behaviour can be swapped without editing in place. **locality**: what changes together lives together. The **deletion
  test**: delete the module in your head; if its complexity reappears across many callers it earned its place, if it just
  moves, it was a pass-through.
- **hot spot**: code that is both hard (complex, long, tangled) and changed often; **pain**: evidence that it costs now.

## Rules
- **Few, batched calls.** Every turn re-reads the whole conversation, so the number of calls drives time and cost. Run all
  of a step's shell commands in one call (`;`-separated, each preceded by an `echo '== <what>'` header), open several files in
  one call (`sed -n` ranges, `head`), and never re-read what you already have.
- **Evidence of pain first.** A proposal needs at least two kinds of evidence, one from the code and one from history: churn, fixes and reverts in the area, copies, a cycle or wrong-way dependency, change coupling, a complexity hot spot,
  a fix that did not hold. A clean area nobody changes is left alone however it looks (YAGNI).
- **Show what it already broke.** Each proposal names the bugs the structure has already caused (the fix commits, or a live
  inconsistency you verified: one copy fixed and its twin not), so the case reads "it broke", not "it might drift". A claim you
  could not verify is left out.
- **The whole repository.** Every part with real churn is considered: back end and front end, each language and module system,
  and appears either in a proposal or in "Considered and left alone".
- **Read before you propose.** Open the files of every proposal, apply the deletion test, and name the real functions and
  types. A measurement alone is never the reason: it shows where to look; the code says what is wrong.
- **Respect decisions.** Read the ADRs and design docs; a proposal against one says which and why the pain now outweighs it.
  Use the project's own domain words (glossary, README, type names).
- **Few, strong, sized.** Three to four proposals, every one strong: a lower-value idea goes to the table, never into a proposal. Each: the problem in two sentences, the evidence, the change (what moves
  where, the new interface in a few lines of signature, what is deleted), the size as a range of days with its basis (files and callers
  counted), the risk, the first safe step, and how the team will know it worked (a test that becomes possible, a count that
  drops, a kind of change that touches one place instead of several). Rank by pain removed per day.
- **Every proposal comes with the guard that keeps it.** Name the check the project's own test run or linter will run so the
  improvement cannot slide back once made: a dependency rule (ArchUnit, NetArchTest, import-linter, dependency-cruiser), a
  convention test ("every caller of moveGroup goes through GroupMoves"), or a lint rule, with where it goes. This is what makes
  the work stick; a proposal without one is half a proposal.
- **Inner-to-outer dependencies are never waved off.** A lower layer importing a higher one (model or storage importing
  services, domain importing web) is reported with the import line and the drift it has caused or allows (a rule copied to work
  around it), as a proposal or a quick win with its small fix; only an ADR that chose it excuses it.
- **Never move a number for its own sake.** A proposal that would only improve a measurement is out. Say what gets easier.
- **Read only.** Do not change code. Write the report in the chat unless the person asked for a file.

## Workflow
Note `git rev-parse --short HEAD` and today's date. Tick off steps 1 to 6 in order.

### 1. The intended structure
README, CONTRIBUTING, CLAUDE.md/AGENTS.md, ADRs and design docs (`git ls-files | grep -iE 'adr|architecture|design|glossary'`),
the top-level layout (`git ls-files | cut -d/ -f1-2 | sort | uniq -c | sort -rn | head -30`). Write down the parts the team
names, the dependency direction it intends, and decisions not to re-litigate. If the person named an area, stay in it.

### 2. Where change lands (history)
```
git log --no-merges --since=12.months --format= --name-only | grep -v '^$' | sort | uniq -c | sort -rn | head -30
git log --no-merges --since=12.months -i -E --grep='fix|bug|regress|revert' --format= --name-only | grep -v '^$' | sort | uniq -c | sort -rn | head -20
```
Then the security fix chains, the most expensive pain there is:
```
git log --no-merges --since=12.months -i -E --grep='CVE-|GHSA-|security|bypass|escalat|leak|incomplete fix|authori[sz]|permission' --format='%h %ad %s' --date=short | head -60
```
For every chain, read the fixes' diffs side by side and name what they had in common: the shared root cause (two
places parsing the same request differently, a rule copied into each handler, state passed implicitly between layers). The
proposal removes that cause, not the latest symptom; say which past fixes it would have made unnecessary.
For each fix in a chain, check every sibling of the code it fixed (the other grant types, endpoints, handlers, resources
implementing the same interface or route family: `git grep -l 'implements <Iface>\|extends <Base>'`) for the same guard: a
sibling without it is a live gap. Verify it by reading; report it in a short "Live gaps found" section (file and symbol, the
fix commit it lacks), routed to private reporting per SECURITY.md when it is a security gap, and use it as the proposal's
strongest evidence.
Group them by the files they touch (`git show --stat`) and the feature their subjects name: three or more fixes in one area,
or an "incomplete fix" of an earlier one, mean a rule is enforced at many call sites instead of one; the structural proposal is
one guard behind one interface, and its evidence includes the handlers that still skip a check their twin applies (file:line).
Leave out lock files, generated files, changelogs and test fixtures. Group by folder: the folders where change and fixes
concentrate are the candidates. For the top files, the partners that change with them (`git log --format=%h -n 200 -- <f>`,
the files of those commits counted).

### 3. What the whole repository looks like
In one call: the modules and who imports whom (per top-level package, its import lines: `git grep -hE '^\s*(using|import|from|require\() ' -- <dir> | sort | uniq -c | sort -rn | head -30`),
the largest and most complex files (`git ls-files | xargs wc -l 2>/dev/null | sort -rn | head -20`, then the longest functions in
the hottest of them), and copies of logic (the same block in several files: for the hottest files, `git grep -nF` a distinctive
line of each long function across the tree). Plot each against step 2: a file that is complex, copied or tangled AND changes
often is a hot spot; a fix in one copy and not its twin is a live gap. For every cycle and every
edge from an inner module (model, domain, core, SPI, storage) to an outer one (services, web, UI, CLI), find the import line
that creates it (`git grep -n 'import <outer package>' -- <inner module>`) and say what it costs (what cannot be built, tested
or replaced alone); dismiss one only with that reading.

### 4. Read the candidates
For each of the best six to eight candidates, read the code: the module's interface and its callers (`git grep -n <name>`),
the copies side by side (`git diff --no-index` the pair), both ends of a cycle or wrong-way edge (the line that creates it),
both files of a hidden coupling (what implicit contract ties them: a format, a list kept in step, a name). Apply the deletion
test. Drop a candidate whose pain does not hold up in the code, and say why in one line.

### 5. Design the change
For each survivor: the deeper module (what goes behind the interface, what callers stop needing to know), the seam (one real
adapter or two? do not add a seam with one implementation unless tests need it), the copies merged into one owner, the cycle
broken by moving the type both sides need or inverting one edge, the coupling made explicit (one source for the list, a shared
type, a contract test). Size it by callers and files counted; name the first safe step (a characterization test, an extract
behind the old interface) and what can stay as it is.

### 6. Write the report, then verify it
```markdown
# Architecture: where change hurts in <repository>, and what to do first
**Recommendation:** <the one proposal to start with and why, in two sentences.>

## 1. <Proposal, named in the project's words>  (<size> days, <risk>)
**Problem.** <Two sentences in plain words.>
**Evidence.** <churn and fixes (command), the code (file:line), and the whole-repository fact: copies, cycle, coupling,
hot spot, a fix that reached one copy only.>
**Change.** <What moves where; the new interface in a few lines; what is deleted.>
**First step.** <The safe first commit, with the characterization test written before it.>
**Worked when.** <What becomes easier, and the test or count that shows it.>  **Guard.** <The check that keeps it, and where.>
...
## Live gaps found
<Only verified ones: file and symbol, what it lacks, the commit that fixed its sibling; "report privately per SECURITY.md"
for security. Omit the section when there are none.>
## Considered and left alone
| Area | Why not now |
## How this was read
<One line: commits read, period, the commit read, areas not read.>
```
Diagrams only where a dependency or flow is easier to see than to read (Mermaid, few nodes). Keep the report tight: a
proposal fits in about 15 lines; evidence lists the strongest three items, not all.
- [ ] Every proposal has a Guard; every security fix chain of three or more fixes is in a proposal or the table with its live-gap
  check done.
- [ ] Every hot spot from steps 2 and 3 (the top ten by churn, every security fix chain, every inner-to-outer edge) is in a
  proposal or in "Considered and left alone" with its reason; sizes are ranges with their basis ("2-4 days: 6 call sites");
  the reply is the report itself, with its key evidence (commits, file:line) in it.
- [ ] Every file:line opened at HEAD; every count from a command; each proposal has two kinds of evidence and a size with its
  basis; no proposal against an ADR without saying so; three to five
  proposals, ranked by pain removed per day.
