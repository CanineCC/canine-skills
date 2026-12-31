# Canine Skills

Skills for your own AI tool from Canine Development, for the work where our scan of your codebase changes the answer: your AI
reviews the most important files itself and then compares its review with the scan (what both found, what only one found), and it
plans your next sprint from the scan, fitted to the time you have, and it writes a value changelog of a release for the people who
decide on the product. Your AI writes, at your cost and in your words; the scan gives it
what reading files cannot: the whole repository at once, its git history, today's vulnerability databases and whether earlier fixes
held. Four more skills work from your repository alone, with no scan: improve the architecture where it hurts, lock today's module
boundaries into a check, review a change against the whole repository, and build test-first. Open source (MIT).

## About these skills

The skills are free, open source and offered as they are. They are our own way of working, written down for an AI agent: steps,
rules and checks for one kind of work each. They are not one of our products, and nothing you buy from us depends on them.

A skill is a preset workflow, and research suggests preset workflows help some models more than others. Microsoft Research's
Freehand study ([arXiv 2612.02442](https://arxiv.org/abs/2612.02442)) found that the strongest models did better with a minimal
harness (one shell, a short prompt and a meter for context, cost and time) than with their own first-party harnesses, while
weaker models still gained from preset workflows. If you work with one of the strongest models, try a task with and without a
skill, and keep what gives the better result. What the skills read from the `cca` MCP server (findings, scores, history) is
data, and it is as useful to an agent that follows no skill at all.

## Get them

**The easy way: ask your AI.** Paste this into your AI tool:

> Get the Canine skills for me from https://github.com/CanineCC/canine-skills . In Claude Code: run `claude plugin marketplace add
> CanineCC/canine-skills` and then `claude plugin install cca@canine`, then turn on their updates: in ~/.claude/settings.json, add
> `"autoUpdate": true` to the `canine` entry under `extraKnownMarketplaces` (the first command wrote that entry). In any other tool: copy the folders under `cca/skills` (each
> holds a SKILL.md) into the folder where you read skills; if you read no skills folder, add a line to AGENTS.md in my project saying
> to read the matching skill there before writing about the codebase. Then tell me in one sentence what you did.

**Claude Code by hand:**

```
claude plugin marketplace add CanineCC/canine-skills
claude plugin install cca@canine
```

(Inside a session: `/plugin marketplace add CanineCC/canine-skills`, then `/plugin install cca@canine`.)

**Keep them up to date.** Claude Code updates a marketplace that is not Anthropic's own only when you turn that on, once: type
`/plugin`, open **Marketplaces**, pick `canine` and choose **Enable auto-update** (or add `"autoUpdate": true` to the `canine`
entry under `extraKnownMarketplaces` in `~/.claude/settings.json`). New versions then arrive by themselves after a session starts.
Without it, run `claude plugin marketplace update canine` now and then.

The plugin brings the
skills, the `cca` MCP server they read from and the `/cca-fix` command. Once installed, your AI picks a skill by itself when you ask
for that kind of work, like any other skill: "write an onboarding note for Lasse", "is this ready to ship?", "release notes for our
customers as a PDF".

The skills are plain Markdown (`SKILL.md`), generated from one source in Canine's own repository. They read their facts through the
`cca` MCP server, which serves data only.

## CCA (for Assure, Assert and CCA)

One MCP server for every product: `/mcp/cca`.

- **MCP server `cca`** at `https://app.assure.canine.dev/mcp/cca` unless `CCA_MCP_URL` says otherwise. **Sign in, no key:** type
  `/mcp` in Claude Code, pick `cca` and sign in. Your browser opens the sign-in page; pick the project and click Allow. That makes
  a key for that one repository; switch it off again on the product's "Set up your AI tool" page. A repository key from a
  product's AI tool page works too (`Authorization: Bearer`), as does an organisation's API key (`cca_…`), which gets the `/v1`
  API as tools instead of the fix loop. Allow `mcp__cca__*`.
- **`/cca-fix`** works the repository's findings: `next_task` (security first), fix every instance with the project's tests run
  before and after, dispute or accept what should not be fixed, until `next_task` returns nothing. Every fix is checked by the
  scan, the way your repository is worked: with branches or pull requests, it commits the fixes to a branch and checks them with
  a branch preview (the scan of that branch: the findings must leave and none may arrive) before it resolves them; straight to
  the default branch, it pushes there and asks for one new scan at the end, which is the check. It ends with that check of all
  its work and the rules the code broke most often, so the next code keeps them.
- **`/cca-scan`** starts a scan of the repository your working tree belongs to (matched by its `origin` remote) through the API,
  with your organisation's API key in `CCA_API_KEY` (scopes `account:read`, `scans:write`, `runs:read`, `results:read`; the
  address is `https://api.canine.dev` unless `CCA_API_URL` says otherwise), waits for the run and reads the scores and open
  findings into the session. It measures the default branch's latest pushed commit, never local changes. It pre-approves only its
  own script.
- **Skills that use the scan** (`skills/`): `compare` (your AI reviews a few files itself, then compares with what the scan found:
  found by both, only by the scan, only by your AI), `sprint-planning` (what to take into the next sprint, security first, fitted to
  the capacity, with what stays out and why) and `value-changelog` (what a release gave the business, which risks it closed and what
  is still at risk, each backed by its commits) and `feedback` (your team's feedback to the scan's makers after a round of work: what
  confused, a rule that fights a deliberate choice, friction, ideas, value and praise, each with its evidence, sent one point at a
  time after you say yes, and their answers read back). In each, the scan is your AI's map: it has read the whole repository, its git history and the
  vulnerability databases, so your AI knows where to look, then opens those files itself, checks each finding in context and adds
  what only reading shows, keeping what the scan measured apart from what it saw. Your AI uses them when you ask for that kind of
  work.
- **Skills that need no scan** (`skills/`): `improve-architecture` (the few structural changes worth making, best first, each with
  its evidence, size and the check that keeps it), `lock-boundaries` (today's module boundaries as a check in your own tests or CI,
  proved to fail on a new breach), `review-change` (a branch or pull request against the whole repository: copies, partner files,
  dependency direction, earlier fixes) and `test-first` (red, then green, reusing what exists; for a feature, the spec's examples
  first; for UI, a real browser run). They work from git and your files. They are the same skills the `ai-sop` plugin holds.
- **Reminder:** when a change touches C#, Java, Kotlin or Scala, a Stop hook reminds the agent to run `check_dependencies` before
  reporting the work done. It never blocks. Turn it off with `CCA_NUDGE=off`.

## ai-sop: a standard operating procedure for AI agents (no scan, any repository)

`claude plugin install ai-sop@canine`, then ask your AI to set the repository up for AI agents, or to bring an earlier setup up
to date. The skill `ai-sop` finds where the repository stands on four levels of autonomy (you operate, you collaborate, you
are consulted, you approve), asks which level the project should run at and whether it can be reached, then closes the gaps:

- `adr-discover` and `adr-target`: the decisions the code already keeps, and the few it should have made, written as ADRs with
  their evidence, including the disciplines of the patterns it uses (domain-driven design, vertical slices, event sourcing,
  events, CQRS, CRUD, read models); where two patterns pull apart, your AI asks you which way the code should go; `adr-enforce`: every decision a build error or a test, strongest first, today's breaches listed so they can only
  shrink, each check proven to fail on a planted breach, and a check that no decision is left without one.
- `spec-by-example`: a feature as rules with examples and open questions, answered before code, each example a test; one test
  layout for every feature. `test-first`, `lock-boundaries`, `improve-architecture` and `review-change` as above.
- At Level 4, `build-control`: cases with a known answer and cases where the right action is none, hidden from the agent doing the
  work, and a gate that accepts or rejects a change by itself; `approval-points`: where the agent stops and asks you, written down
  and guarded.

Per language (`languages/`): the strongest checks the language has, the test tools to use where a repository has none, and how
examples become tests, for C#, TypeScript and JavaScript, Python, Java, Kotlin, Scala, Go, Rust, Swift, Dart, Ruby, PHP,
Elixir and Erlang; for any other language, the same rules with its own tools. It records what it did in
`.ai-sop/state.json`, so running it again applies only what is new and never overwrites a decision you edited.

## Assay

- **Key:** an organisation API key with the scope `results:read`, from Assay's "Your AI assistant" page, in `ASSAY_API_KEY`.
- **MCP server `assay`** (`/mcp/assay`): READ-ONLY. list_codebases, get_codebase, get_report (the decision report's text and
  verdict) and explain_dimension (what a dimension means for a deal and who should care). It changes no code and orders nothing.
  Allow `mcp__plugin_assay_assay__*`.
- **Skill** `due-diligence`: a memo on one codebase for the people deciding: what you would inherit, the risks that carry a price,
  what to ask the seller and what the seller should fix or disclose before closing. Where you have the code, your AI opens what the
  report points to. With no Assay key but the `cca` server connected, it writes the memo from that project's latest scan and says that
  nothing in it is verified.

## ID0

For people whose organisation uses ID0. Install it with `claude plugin install id0@canine`, then type `/mcp`, pick `id0` and sign in: there is no key.

- **Command** `/id0:id0`: your AI takes the next task that waits for it, does it, hands it in and takes the next, until there is none.
  With text after the command it hands that in first: an idea, a bug, a wish, a customer's mail.
- **MCP server `id0`** at `https://app.id0.canine.dev/mcp`. Allow `mcp__plugin_id0_id0__*`.
- **Hooks** that keep the Sessions page true: they tell ID0 when a chat that uses it works, waits, stops or fails. They send one word, a
  running number and, after a failure, the kind of error, and nothing of what the chat says. A chat that never asked ID0 for work sends
  nothing.

## What changed

`/cca-fix` says which version it is, and the `cca` server says which version is the newest: when yours is older, your AI tells
you once and goes on with the work. It never updates itself. To update in Claude Code: `/plugin marketplace update canine`, or
switch on auto-update for `canine` under `/plugin`, Marketplaces.

### cca 5.8.0

- When `/cca-fix` sets up Canine Code Linter (CCL) in a pipeline, it picks the image for the repository's languages from the setup
  index (C# is in every image; TypeScript or JavaScript, Go, Python, Java, and pipelines and Docker files are parts of their own), so
  the pipeline downloads only what the repository needs.

### cca 5.7.0

- When a repository has no pipeline that checks each change, `/cca-fix` offers to set up Canine Code Linter (CCL), the free
  linter, from its published setup answers at https://ccl.canine.dev/api/v1/setup/index.json, and only with your yes. If the
  answers cannot be read it says so and stops: it never writes a pipeline from memory.
- A finding that is wrong in one place is ignored by its fingerprint (`ccl ignore`), not by switching the whole rule off.

### cca 5.6.0

- `test-first` builds a feature from its spec's examples first, and checks a change to what users see in a real browser.
- The skills that need no scan are also in the new `ai-sop` plugin, which sets a repository up for AI agents at the autonomy
  level you choose.

### cca 5.1.0

- `/cca-fix` checks every fix with the scan, the way your repository is worked. With branches or pull requests, it puts the
  fixes on a branch and checks them with a branch preview (a scan of that branch) before it marks anything fixed: the findings
  must leave, and no new finding may arrive. Straight to the default branch, it pushes there and asks for one new scan at the end,
  which is the check.
- It runs your tests before and after each fix; a passing test that turns red means the fix is not done.
- Its report ends with how the work was checked and the rules your code broke most often, so new code can keep them.
- It never builds a checker of its own with its own limits: the scan is the check.
- It tells you when a newer `/cca-fix` exists.
