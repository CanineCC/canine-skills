using System.Text.RegularExpressions;
using Xunit;

namespace Architecture.Tests;

/// <summary>
/// Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in
/// <see cref="AdrFolder"/> and its status in any common form ("Status: Accepted", "**Status:** Accepted", a "## Status"
/// heading, a "| Status | Accepted |" table row, or "status:" in front matter); an ADR whose status cannot be read fails. For an accepted one, takes the lines
/// under its "## Enforced by", or, for an adopted ADR kept in its own format, under its file name in the register
/// <see cref="Register"/>, of the form <c>- `kind`: `path` …</c>, and fails when there are none, a kind is unknown, a path
/// does not exist, or a <c>review-only</c> line gives no reason. Proposed and superseded decisions are not checked.
/// Copy this file into the existing test project and set <see cref="AdrFolder"/>.
/// </summary>
public class AdrsAreEnforcedTests
{
    /// <summary>The ADR folder, from the repository root.</summary>
    const string AdrFolder = "docs/adr";

    /// <summary>The register for adopted ADRs whose text stays as it was: "## &lt;file name&gt;" then its lines.</summary>
    const string Register = "enforced-by.md";

    static readonly string[] Kinds = ["compile", "analyzer", "architecture-test", "behaviour-test", "review-only"];
    static readonly Regex Line = new(@"^- `(?<kind>[a-z-]+)`:\s*(?<rest>.*)$");
    static readonly Regex FirstPath = new(@"^`(?<path>[^`]+)`");

    [Fact]
    public void Every_accepted_decision_names_an_enforcement_that_exists()
    {
        var root = RepositoryRoot();
        var folder = Path.Combine(root, AdrFolder);
        Assert.True(Directory.Exists(folder), $"no ADR folder at {AdrFolder}: set AdrFolder at the top of this test");

        var problems = new List<string>();
        var registerPath = Path.Combine(folder, Register);
        var register = File.Exists(registerPath) ? File.ReadAllText(registerPath) : "";
        foreach (var adr in Directory.EnumerateFiles(folder, "*.md").Order())
        {
            var name = Path.GetFileName(adr);
            if (name == Register || name.Equals("README.md", StringComparison.OrdinalIgnoreCase)
                || name.StartsWith("template", StringComparison.OrdinalIgnoreCase)) continue;
            var text = File.ReadAllText(adr);
            var status = StatusOf(text);
            if (status is null) { problems.Add($"{name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)"); continue; }
            if (!status.StartsWith("accepted", StringComparison.OrdinalIgnoreCase)) continue;

            var lines = EnforcedBy(text);
            if (lines.Count == 0) lines = Section(register, Regex.Escape(name));
            if (lines.Count == 0) { problems.Add($"{name}: accepted, but no line under '## Enforced by'"); continue; }
            foreach (var line in lines)
            {
                var m = Line.Match(line);
                if (!m.Success) { problems.Add($"{name}: '{line}' is not '- `kind`: `path` …'"); continue; }
                var kind = m.Groups["kind"].Value;
                var rest = m.Groups["rest"].Value.Trim();
                if (!Kinds.Contains(kind)) { problems.Add($"{name}: unknown kind '{kind}' (one of {string.Join(", ", Kinds)})"); continue; }
                if (kind == "review-only")
                {
                    if (rest.Length < 20 || rest.Contains("not yet enforced", StringComparison.OrdinalIgnoreCase))
                        problems.Add($"{name}: review-only needs the reason no check can decide it and what a reviewer looks for");
                    continue;
                }
                var path = FirstPath.Match(rest);
                if (!path.Success) { problems.Add($"{name}: '{kind}' names no file or setting in backticks"); continue; }
                var file = Regex.Replace(path.Groups["path"].Value, @"([:#].*)$", "");
                if (!File.Exists(Path.Combine(root, file)) && !Directory.Exists(Path.Combine(root, file)))
                    problems.Add($"{name}: '{kind}' names {file}, which does not exist");
            }
        }

        Assert.True(problems.Count == 0, "Decisions without a working enforcement:\n" + string.Join("\n", problems));
    }

    static List<string> EnforcedBy(string text) => Section(text, "Enforced by");

    /// <summary>The "- " lines under the level-2 heading whose text matches <paramref name="heading"/> (a regex).</summary>
    static List<string> Section(string text, string heading)
    {
        var section = Regex.Match(text, @"^## " + heading + @"\s*$(?<body>.*?)(?=^## |\z)", RegexOptions.Multiline | RegexOptions.Singleline);
        if (!section.Success) return [];
        return section.Groups["body"].Value.Split('\n').Select(l => l.TrimEnd()).Where(l => l.StartsWith("- ")).ToList();
    }

    /// <summary>The status in any common form, lower-cased, or null when none can be read.</summary>
    static string? StatusOf(string text)
    {
        var forms = new[]
        {
            @"^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}(?<s>[A-Za-z]+)",               // Status: X, **Status:** X, **Status**: X
            @"^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}(?<s>[A-Za-z]+)",             // ## Status, then the value on its own line
            @"\A---\s*$.*?^status:\s*""?(?<s>[A-Za-z]+)",                      // front matter
            @"^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}(?<s>[A-Za-z]+)",          // a table row: | **Status** | Accepted |
        };
        foreach (var form in forms)
        {
            var m = Regex.Match(text, form, RegexOptions.Multiline | RegexOptions.Singleline | RegexOptions.IgnoreCase);
            if (m.Success) return m.Groups["s"].Value.ToLowerInvariant();
        }
        return null;
    }

    static string RepositoryRoot()
    {
        var fromEnvironment = Environment.GetEnvironmentVariable("ADR_REPOSITORY_ROOT");
        if (!string.IsNullOrEmpty(fromEnvironment)) return fromEnvironment;
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (Directory.Exists(Path.Combine(dir.FullName, ".git")) || File.Exists(Path.Combine(dir.FullName, ".git")))
                return dir.FullName;
        throw new InvalidOperationException("no repository root above the test's folder; set ADR_REPOSITORY_ROOT");
    }
}
