# The state file: `.ai-sop/state.json` in the repository

The state file is how a second run knows what the first run did. It is committed with the repository. Every skill in this
plugin reads it at the start and updates it at the end. Nothing else is stored anywhere.

```json
{
  "schema": 1,
  "pluginVersion": "0.1.0",
  "updated": "2026-01-15",
  "targets": [
    { "kind": "default", "level": 3, "reason": "most work has no control yet" },
    { "kind": "dependency updates", "level": 4, "control": "controls/dependency-updates", "reason": "the control covers it" }
  ],
  "languages": [
    { "name": "csharp", "file": "languages/csharp.md", "version": 1 }
  ],
  "adrs": [
    {
      "path": "docs/adr/0003-the-domain-depends-on-nothing.md",
      "origin": "discovered",
      "hash": "9f2c1e7a0b3d4c5e6f708192a3b4c5d6e7f80912",
      "enforcedBy": [
        { "kind": "compile", "where": "src/Domain/Domain.csproj has no project references", "provenToBite": "2026-01-15" },
        { "kind": "architecture-test", "where": "tests/Architecture.Tests/LayerTests.cs", "provenToBite": "2026-01-15" }
      ],
      "exceptions": 0
    }
  ],
  "standards": [
    { "id": "test-layout", "version": 1, "adr": "docs/adr/0007-how-tests-are-organised.md" }
  ],
  "standingOrders": "CLAUDE.md",
  "controls": [],
  "approvalPoints": "CLAUDE.md"
}
```

## Fields

- **schema**: the layout of this file. A later plugin version that changes the layout says how to move up in UPGRADES.md.
- **pluginVersion**: the plugin version the repository was last brought up to. A rerun applies every UPGRADES.md entry
  above it, in order.
- **targets**: the chosen level per kind of work. `default` covers every kind not listed. A kind at Level 4 names its
  control.
- **languages**: the language files used and their versions. A newer version of a language file (a better tool, a
  changed licence) is applied on a rerun.
- **adrs**: every ADR this plugin wrote or adopted.
  - **origin**: `discovered` (a good choice the code already follows), `target` (a choice that should have been made),
    `standard` (one of the plugin's standard ADRs), `adopted` (an ADR that existed before the plugin, recorded as it is).
  - **hash**: `git hash-object <path>` when the plugin last wrote or adopted it. A different hash on a rerun means a
    person edited the ADR: the plugin never overwrites it, it proposes its change as a diff.
  - **enforcedBy**: one entry per check, `kind` one of `compile`, `analyzer`, `architecture-test`, `behaviour-test`,
    `review-only`; `where` is the file or setting; `provenToBite` the date a planted violation last failed it.
  - **exceptions**: how many known breaches the check lists today. A rerun reports the change; the number may only fall.
- **standards**: the standard ADRs taken, with their version. A newer version is offered on a rerun, never forced.
- **standingOrders**, **approvalPoints**: the instruction file holding the block between `<!-- ai-sop:begin -->` and
  `<!-- ai-sop:end -->`.
- **controls**: one entry per control: the kind of work, where the gate runs, where the facit lives (described, never its
  contents), its size, and the date it last rejected a planted bad change.

## Three starting points

- **No state file, no ADRs**: a fresh run.
- **No state file, but ADRs or architecture checks exist**: adopt. Record every existing ADR as `adopted` with its hash,
  find what already enforces it, and change nothing a person wrote. Gaps become proposals.
- **A state file**: a rerun. See the rerun steps in SKILL.md.
