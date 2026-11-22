---
name: review-change
description: "Reviews a change (a branch, pull request, commit range or uncommitted work) before it is merged, on three axes: does it keep the project's own standards, does it do what was asked, and does it fit the whole repository (logic that already exists elsewhere, files that always change with the ones touched, dependency direction and cycles, problems this code has had and fixed before, new dependencies with known vulnerabilities). Ends with a merge verdict and the fixes. Use when someone asks to review a branch, a PR, a diff or work in progress, or asks whether a change is safe or good to merge."
---

# Review a change against the whole repository

A diff shows only the lines that changed. Most of what lets code slide back is outside it: a helper that already existed and
was written again, a file that always changes with this one and was left behind, a dependency that now points the wrong way,
a mistake the team already fixed twice. This review reads the diff, then reads the repository around it, and gives the person
a verdict and the fixes. It is advice to the person, not a gate: it never blocks or triggers anything.

## Words
- **base**: the commit the change starts from (`git merge-base <target> HEAD`); **the diff**: `git diff <base>...HEAD`, or
  `git diff HEAD` for uncommitted work.
- **issue**: a problem in the change the person should fix before merging (wrong behaviour, a security hole, a copy of
  existing logic, a broken dependency rule, a missed partner file, a repeat of a fixed mistake). **note**: worth knowing, not
  blocking. A matter of taste is neither: leave it out.

## Rules
- **Few, batched calls.** Every turn re-reads the whole conversation, so the number of calls drives time and cost. Run all
  of a step's shell commands in one call (`;`-separated, each preceded by an `echo '== <what>'` header), open several files in
  one call (`sed -n` ranges, `head`), and never re-read what you already have.
- **Defaults.** Target: the default branch (`git symbolic-ref --short refs/remotes/origin/HEAD`, else `main`/`master`). Change:
  the current branch against it; with no commits ahead, the uncommitted work. The person's words win. Read only: never commit,
  push, or change files; you may run the project's tests and linters.
- **Every issue is proven.** Each has file:line in the change, what is wrong, the evidence (the other file:line, the command
  and its output, the commit), and the fix in one or two sentences. Open every file:line you cite at the change's HEAD. An
  issue you cannot prove is a question, said as one.
- **The repository overrides the baseline.** A documented project rule wins over general advice; skip anything a configured
  linter, formatter or type checker already enforces (read their config first).
- **No taste.** No comment on a matter of style the project has not chosen.

## Workflow
Tick off steps 1 to 7 in order.

### 1. Pin the change
```
git rev-parse --abbrev-ref HEAD; B=$(git merge-base <target> HEAD); git log --oneline $B..HEAD; git diff --stat $B...HEAD
```
An empty diff stops here with that sentence. Note the files, the languages, and whether lock files or manifests changed.

### 2. What was asked (Spec axis)
Find the intent: issue references in the commit messages (`#123`, `Fixes`, a ticket key), a spec or plan under `docs/`,
`specs/` or `.scratch/` matching the branch, the PR description if the person gave it, else the commit messages. Report what
was asked and is missing or partial, what was done that was not asked (scope creep), and what looks implemented but wrong.
With no intent anywhere, say so and review against the commit messages.

### 3. The project's own standards (Standards axis)
Read CLAUDE.md, AGENTS.md (and nested ones, and rule files under `.claude/` or `.cursor/`), CONTRIBUTING, CODING_STANDARDS, the ADRs touching the changed area and the lint/type config. Check
the diff against each rule that applies; cite the rule's file:line. Then the judgement calls a reviewer would raise (names that
hide what code does, a function doing several jobs, speculative options nobody asked for, a long chain the caller should not
know), each labelled "possible", one line each, only where it would change the code.

### 4. The whole repository (what the diff cannot show)
Work each check below on the change, and keep only what you prove:
- **Already exists.** For each new function, class, constant table or block over ~8 lines: take two distinctive lines and
  `git grep -nF` them, and grep the names of what it does (`git grep -nE 'def <verb>|function <verb>|<verb>\('`). A near-identical
  helper elsewhere: the issue names it and says to call it. Name EVERY copy of the duplicated logic in the repository (grep
  its key calls, e.g. the two functions it chains), so the fix folds them all.
- **The direction the project chose.** For a security or error-handling choice in the change (fail open or closed, retry,
  swallow), find the commits that set the project's direction for it (`git log -i -E --grep='fail.?closed|fail.?open|deny by
  default|<the guard>' --format='%h %s' | head`) and cite them when the change goes against it.
- **What callers and clients now see.** For each changed behaviour: which requests, callers or users get a different result
  (a 403 where it used to pass, an exception where it used to log and continue); a visible change not in the intent is an
  issue or a note.
- **What changes like this also touched.** Find the past commits most like this one (same files or folder, similar subject:
  `git log --no-merges --format=%h -n 30 -- <main changed file>`, plus `git log --no-merges -i --grep='<key word of the
  change>' --format=%h -n 20`) and `git show --stat` them: the docs, upgrade or migration notes, changelogs, tests, configs
  and translations they changed alongside the code are the project's convention. A security or behaviour change without the
  note the project writes for such changes (e.g. `docs/**/upgrading/**`, `CHANGELOG*`, release notes) is an issue.
- **Left behind.** For each changed file, the files that changed with it in the past (`git log --format=%h -n 200 -- <file>`,
  then the files those commits touched, counted; pairs in 5+ commits, not its own test). A partner the change does not touch: read it; if the change makes it wrong or stale (a schema and its migration, a
  client and its server, a type and its serializer, docs of a changed API), an issue; otherwise drop it.
- **Dependency direction.** Read each added import line against the layers the project documents (ADRs, architecture
  tests, folder names such as domain, core, infrastructure, web) and the folders the project keeps apart (`git grep` who else imports so). A new cycle or an inner layer depending on an outer one is an issue unless an ADR or the commit says why; a
  new dependency between modules is a note with its reason.
- **A known mistake again.** If the change adds another instance of a kind of problem the repository has already fixed
  elsewhere (string-built SQL, swallowed exceptions, a secret in config, an unchecked input: `git log -i -E --grep='<kind>'
  --format='%h %s' | head`), an issue that names the earlier fixes.
- **Fixed before.** `git log --no-merges -i -E --grep='fix|revert' --format='%h %s' -- <changed files> | head`, and for code
  the change copies or replaces, the history of the original (`git log -L<start>,<end>:<file> --format='%h %s' | grep -E
  '^[0-9a-f]{7,} '`). Read the ones whose subject matches: a change that undoes, works around or reintroduces an earlier fix
  is an issue, and the issue cites every such commit.
- **New or changed dependencies.** For each package added or bumped in a manifest or lock: the version that ships (the lock's),
  then OSV (`curl -s -X POST https://api.osv.dev/v1/querybatch -d '{"queries":[{"package":{"ecosystem":"<eco>","name":"<n>"},"version":"<v>"}]}'`)
  A known vulnerability whose affected function the code reaches: an issue.
- **Security first.** Any input reaching a query, a shell, a path, a template or a deserializer in the diff: trace it to its
  source and to the guard the codebase uses elsewhere for the same call (`git grep -n <the guard>`); missing guard, an issue.

### 5. Tests
Which tests cover the changed behaviour (`git grep -l <symbol> -- '*test*' '*spec*'`)? New behaviour without a test, or a
test that cannot fail (asserts nothing, mocks the thing under test), is an issue. Run the narrowest relevant test command if
it runs in a few minutes here, with the project's own package manager and lock (never `npx <tool>` for a tool the project
pins: it may fetch an unrelated package); say what you ran and what it showed, or why you did not.

### 6. Verdict
- **Merge**: no issues. **Merge after fixes**: issues with clear fixes. **Do not merge yet**: wrong behaviour, a security
  issue, or a design question the owner must answer.

### 7. Write the review, then verify it
```markdown
# Review: <branch> into <target> (<n> commits, <files> files)
**Verdict:** <Merge | Merge after fixes | Do not merge yet>: <one sentence why>.

## Issues (fix before merging)
1. **<What is wrong, in plain words.>** `<file:line>`. <Evidence: the other place, the command, the commit.> **Fix:** <how.>
## Notes
- <Not blocking; one line each.>
## What was asked vs what was done
<Spec axis: missing, extra, wrong; or "no intent found; reviewed against the commit messages".>
## Checked
<One line each: standards read, copies searched, partner files read, dependency check, dependencies looked up, tests run.>
```
Issues ordered: security, wrong behaviour, repeats of known mistakes, copies, partner files left behind, dependency direction,
the rest. No empty section except "Issues" (write "None.").
Keep the review about the change: nothing about this session's tools, setup or caches.
- [ ] Every file:line opened at HEAD and holds what you name; every "already exists" shows both places; every partner issue
  says what is now wrong in it; nothing a configured tool enforces; no taste.
State what git or the files show as fact (a missing sign-off, a convention every comparable commit follows); ask only what
nothing in the repository can answer.
