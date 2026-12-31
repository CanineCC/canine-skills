# C# (.NET)

Version: 6
Picks verified: December 2026. Check a pick's licence and maintenance again before adding it to a repository.

## Enforcement, strongest first

Use the strongest rung that can express the ADR. Every rung below is proven to bite before it counts (plant a violation, build
or test fails naming the decision, remove it, green).

### 1. The compiler itself
- **Layers as projects.** A layer that must not know another is its own project without a reference to it: the reference is
  missing, so a breach does not compile. The strongest and cheapest rule there is. Where the code already has the layers as
  projects, lock the references with `lock-boundaries` so nobody adds one.
- **Visibility.** `internal` for everything outside a project's public entry; `InternalsVisibleTo` only for its own test
  project. `sealed` by default where inheritance is not a design point.
- **The type system.** An ADR about values (an id is never a bare `string`, money is never a `double`) becomes a type:
  a `readonly record struct MemberId(string Value)`, a `Money` type. A wrong value then does not compile.
- **Nullability.** `<Nullable>enable</Nullable>` with `<WarningsAsErrors>nullable</WarningsAsErrors>` turns a missed null
  check into a build error. On an existing codebase, enable it per project or folder (`#nullable enable`) and widen it over
  time; record the projects not yet covered as the ADR's exceptions.

### 2. An analyzer set to error
- **Banned APIs** ("never `DateTime.Now`, use the clock", "never `Task.Result`"): `Microsoft.CodeAnalysis.BannedApiAnalyzers`
  with a `BannedSymbols.txt` at the root (`T:System.DateTime;Use IClock` per line, the reason after `;`), added to every
  project as `<AdditionalFiles Include="$(MSBuildThisFileDirectory)BannedSymbols.txt" />` in `Directory.Build.props` (without it the
  analyzer bans nothing), and `dotnet_diagnostic.RS0030.severity = error` in `.editorconfig`.
- **Built-in rules** (CA and IDE rules: async, disposal, naming): set each one the ADR needs to `error` in `.editorconfig`
  (`dotnet_diagnostic.CA2007.severity = error`), and `<EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>` for IDE rules.
- **"This part must not use that"** inside one project, by folder or namespace (models that must not know persistence, a
  feature folder that must not reach into another): the `Architecture.Analyzers` template in `csharp/` next to this file.
  See "The architecture rule" below.
- **Anything else the compiler can see** (a handler that must be `sealed`, an endpoint that must declare its authorisation,
  a test without an example id): a small analyzer of its own in the same project, one `DiagnosticAnalyzer` per ADR, id
  `ARCHnnn`, written test-first with the same test harness (`csharp/Architecture.Analyzers.Tests`).

### 3. An architecture test
For rules that need the whole assembly at once rather than one line of code (naming conventions across a layer, "every
class implementing `IHandler` lives in `Handlers`", dependency rules between projects not yet split): `NetArchTest.Rules`
or `ArchUnitNET` in the existing test project. Dependency rules between projects go through `lock-boundaries`.

### 4. A behaviour test
For an ADR about behaviour (retries, idempotency, an audit entry on every change): a test at the seam that shows it, named
after the decision.

## A build red before the setup

Exempt the named item, never the class of warning:
- A vulnerable package with no fixed release (NU1901 to NU1904 under `TreatWarningsAsErrors`): suppress each advisory by
  its URL, `<NuGetAuditSuppress Include="https://github.com/advisories/GHSA-xxxx-xxxx-xxxx" />` in an `ItemGroup` of
  `Directory.Build.props`, with a comment naming the package and why. Never `NoWarn` or `WarningsNotAsErrors` on NU190x:
  that lets every future vulnerable package through.
- A compiler or analyzer warning in one place: `#pragma warning disable <id>` around that line with the reason, or a
  `[SuppressMessage]` with `Justification`, never a project-wide `NoWarn`.
- A failing test: mark that one test skipped with the reason and the question for the person, never filter the project.

## The architecture rule

`csharp/Architecture.Analyzers` makes "this part must not use that" a compile error with the ADR's id in the message.

1. Copy `csharp/Architecture.Analyzers` to `tools/Architecture.Analyzers` and `csharp/Architecture.Analyzers.Tests` to
   `tests/Architecture.Analyzers.Tests` (add both to the solution; the tests run with the others).
2. Wire it into every C# project from `Directory.Build.props` at the root (create it, or add the item group to the existing
   one):
   ```xml
   <ItemGroup Condition="'$(MSBuildProjectName)' != 'Architecture.Analyzers' and '$(Language)' == 'C#'">
     <ProjectReference Include="$(MSBuildThisFileDirectory)tools/Architecture.Analyzers/Architecture.Analyzers.csproj"
                       OutputItemType="Analyzer" ReferenceOutputAssembly="false" PrivateAssets="all" />
     <AdditionalFiles Include="$(MSBuildThisFileDirectory)architecture-rules.txt" />
     <AdditionalFiles Include="$(MSBuildThisFileDirectory)architecture-exceptions.txt"
                      Condition="Exists('$(MSBuildThisFileDirectory)architecture-exceptions.txt')" />
   </ItemGroup>
   ```
   With central package management (`Directory.Packages.props`), move the analyzer's package versions there. With
   `RestorePackagesWithLockFile`, the new project reference changes `packages.lock.json`: restore once and commit it (a CI
   restore in locked mode fails until you do).
3. Write the rules in `architecture-rules.txt` at the root, one per line, each naming its ADR:
   ```
   forbid path:src/App/Models/ -> SqlKata        # ADR-0004 models know nothing about how they are stored
   forbid ns:App.Domain -> App.Infrastructure    # ADR-0002 the domain depends on nothing outward
   ```
   `path:` matches files by their path from the root, `ns:` by the namespace they declare. The right-hand side is a
   namespace or a full type name. Using a type there (a declaration, a call, a construction) is `ARCH001`; a `using`
   directive alone is not. A line that cannot be read, or names no ADR, is `ARCH003`.
4. Build. Today's breaches fail. Turn them into the baseline in one line, then build again (green):
   ```
   { echo '# Known breaches when the rules were written. Remove a line when its file is fixed; never add one.'
     dotnet build 2>&1 | grep -oE 'error ARCH001: [^ ]+ must not use [^ ]+' \
       | sed -E 's/error ARCH001: ([^ ]+) must not use ([^ ]+)/\1 -> \2/' | sort -u; } > architecture-exceptions.txt
   ```
   An exception is one file and one type: a new type used in that file still fails, and so does the same type in another
   file. An exception that matches nothing any more is `ARCH002`, so the list can only shrink.
5. Prove it bites: add a file under a forbidden path that uses a forbidden type (build fails with `ARCH001` and the ADR),
   delete it (green); add a line to the exceptions for a file and type that are not used (`ARCH002`), delete it (green).
6. Record in the ADR: `Enforced by: compile error ARCH001 (architecture-rules.txt, line <n>); exceptions: <count>`.

## The ADR meta-check

`csharp/AdrsAreEnforced/AdrsAreEnforcedTests.cs` goes into the existing test project (set `AdrFolder` at its top). It reads
every ADR's status in any common form (`Status: Accepted`, `**Status:** Accepted`, a `## Status` heading, a `| Status | Accepted |`
table row, `status:` in front matter); an ADR whose status cannot be read fails. For an accepted ADR it takes the lines under its "## Enforced by",
or, for an adopted ADR kept in its own format, under `## <its file name>` in the register `enforced-by.md` in the ADR
folder, and fails when there is no line, a line has an unknown kind, a line names a file that does not exist
(`path:line` and `path#Name` are read as `path`), or a `review-only` line gives no reason. Proposed and superseded ADRs
are not checked. Prove it bites: set one accepted ADR's only enforcement line to a
file that does not exist, run the tests (fails naming the ADR), put it back (green).

## Tests

Use what the repository already has when it works. Where it has nothing:

| Need | Pick | Why |
|---|---|---|
| Test framework | xUnit v3: `xunit.v3.mtp-off` with `xunit.runner.visualstudio` 4.0.2 or later and `<OutputType>Exe</OutputType>`; a repository on `xunit` 2 keeps it until its own upgrade, but the publisher no longer develops it | Plain code, a new class instance per test, one test runs from the command line (`dotnet test --filter`), the most common choice in current .NET code |
| Assertions | Shouldly, or xUnit's own `Assert` | Failure messages show expected and actual; MIT licence. FluentAssertions from version 8 needs a paid licence for commercial use: keep version 7 where it exists, do not add version 8 without one |
| Test doubles | Hand-written fakes; NSubstitute where a library is wanted | Mock only what crosses a process boundary (network, clock, randomness, a paid API). Moq 4.20.0 shipped a sponsorship component that read the developer's e-mail address; if Moq is kept, stay on a version without it |
| HTTP seam | `WebApplicationFactory` (Microsoft.AspNetCore.Mvc.Testing) | Drives the real pipeline in process |
| Database seam | Testcontainers with the real database engine | An in-memory provider passes queries the real database rejects |
| Browser | Playwright: `Microsoft.Playwright` with xUnit, or the front end's own Playwright in TypeScript when the UI is a separate front end | One browser tool for every language in the repository |

Red-green: `dotnet test --filter "FullyQualifiedName~<TestName>"` runs one test; see it fail on an assertion (not a
compile error) before writing the code.

## Specification by example

Plain xUnit, no Gherkin runner, unless people who do not read C# write the scenarios (then Reqnroll, the successor of
SpecFlow). The layout is the standard ADR "how tests are organised"; in C#:

| Spec | xUnit |
|---|---|
| Feature | a folder (namespace) in the one specs project |
| Rule | an optional sub-folder |
| Background (the shared Given) | a class; its constructor sets up the Given (xUnit makes a new instance per test) |
| Scenario | a method, `[Fact]` |
| Scenario outline | `[Theory]` with `[InlineData]` or `[MemberData]` |
| Example id | `[Example("ORD-1")]` on the method |

The specs project references only the public entry of the system (its API or application layer), never its internals or
the database: a missing project reference makes a breach a compile error.

Setting it up:
1. A project whose assembly name ends in `.Specs` (`<Product>.Specs`), xUnit, a reference to the public entry only.
2. `csharp/Specs/ExampleAttribute.cs` into it, its namespace changed to the project's root namespace.
3. `csharp/Specs/SpecsMatchTheirExamplesTests.cs` into it (same namespace; set `SpecFolder`). It fails when an example of an
   `Agreed` spec has no scenario, a scenario's id is in no spec, two scenarios prove one example, a scenario sits in
   another feature's folder, or a spec with open questions is `Agreed` or already has scenarios.
4. The architecture analyzer (see "The architecture rule" above) already holds `SpecsLayoutAnalyzer` for every project whose assembly name ends in
   `.Specs`: `ARCH101` a `[Fact]` or `[Theory]` without `[Example]`, `ARCH102` a scenario class outside a feature folder.
   Only the class named `SpecsMatchTheirExamplesTests` is exempt.
5. Prove each bites: a scenario without `[Example]` (does not compile, ARCH101); one in the project's root namespace
   (ARCH102); an example added to an agreed spec with no scenario (the meta-check fails naming it); then remove each.
