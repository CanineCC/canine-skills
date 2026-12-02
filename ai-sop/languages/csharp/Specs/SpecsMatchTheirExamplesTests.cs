using System.Reflection;
using System.Text.RegularExpressions;
using Xunit;

namespace Specs;

/// <summary>
/// The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
/// one scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
/// scenarios while its spec still has open questions.
/// A spec is docs/specs/&lt;feature&gt;.md with "Status: Draft" or "Status: Agreed", examples as
/// "### Example ORD-1: …" and open questions as "- [ ] …" (answered: "- [x] … answer") under "## Open questions".
/// The feature folder OrderCancellation belongs to order-cancellation.md.
/// Copy this file into the specs project; set <see cref="SpecFolder"/>.
/// </summary>
public class SpecsMatchTheirExamplesTests
{
    /// <summary>The spec folder, from the repository root.</summary>
    const string SpecFolder = "docs/specs";

    static readonly Regex ExampleId = new(@"^### Example (?<id>[A-Z][A-Z0-9]*-\d+):", RegexOptions.Multiline);
    static readonly Regex OpenQuestion = new(@"^- \[ \] (?<q>.+)$", RegexOptions.Multiline);
    static readonly Regex Status = new(@"^Status:\s*(?<s>\w+)", RegexOptions.Multiline);

    [Fact]
    public void Every_agreed_example_has_one_scenario_and_every_scenario_an_example()
    {
        var specs = ReadSpecs();
        var scenarios = Scenarios();
        var problems = new List<string>();

        foreach (var (id, group) in scenarios.GroupBy(s => s.Id).Select(g => (g.Key, g.ToList())))
        {
            if (group.Count > 1)
                problems.Add($"{id} is proved by {group.Count} scenarios ({string.Join(", ", group.Select(s => s.Name))}): one example, one scenario");
            foreach (var s in group)
            {
                var home = specs.FirstOrDefault(spec => spec.Examples.Contains(id));
                if (home is null) problems.Add($"{s.Name} proves {id}, which no spec in {SpecFolder} holds");
                else if (home.Name != s.Feature)
                    problems.Add($"{s.Name} proves {id} from {home.Name}.md, but sits in the feature folder for {s.Feature}.md");
            }
        }

        foreach (var spec in specs)
        {
            var proved = scenarios.Where(s => s.Feature == spec.Name).ToList();
            if (spec.OpenQuestions.Count > 0 && (spec.Status == "Agreed" || proved.Count > 0))
                problems.Add($"{spec.Name}.md has open questions ({string.Join("; ", spec.OpenQuestions)}): answer them before it is agreed or built");
            if (spec.Status != "Agreed") continue;
            foreach (var id in spec.Examples.Where(id => !scenarios.Any(s => s.Id == id)))
                problems.Add($"{id} in {spec.Name}.md has no scenario");
        }

        Assert.True(problems.Count == 0, "Specs and scenarios disagree:\n" + string.Join("\n", problems));
    }

    sealed record Spec(string Name, string Status, List<string> Examples, List<string> OpenQuestions);
    sealed record Scenario(string Id, string Name, string Feature);

    static List<Spec> ReadSpecs()
    {
        var folder = Path.Combine(RepositoryRoot(), SpecFolder);
        if (!Directory.Exists(folder)) return [];
        return Directory.EnumerateFiles(folder, "*.md").Order().Select(f =>
        {
            var text = File.ReadAllText(f);
            var open = text.Contains("## Open questions")
                ? OpenQuestion.Matches(text[text.IndexOf("## Open questions", StringComparison.Ordinal)..]).Select(m => m.Groups["q"].Value.Trim()).ToList()
                : [];
            var status = Status.Match(text) is { Success: true } m ? m.Groups["s"].Value : "Agreed";
            return new Spec(Path.GetFileNameWithoutExtension(f), status,
                ExampleId.Matches(text).Select(e => e.Groups["id"].Value).ToList(), open);
        }).ToList();
    }

    static List<Scenario> Scenarios()
    {
        var assembly = typeof(ExampleAttribute).Assembly;
        var root = assembly.GetName().Name!;
        return assembly.GetTypes()
            .SelectMany(t => t.GetMethods(BindingFlags.Public | BindingFlags.Instance | BindingFlags.DeclaredOnly)
                .Select(m => (Type: t, Method: m, Example: m.GetCustomAttribute<ExampleAttribute>())))
            .Where(x => x.Example is not null)
            .Select(x => new Scenario(x.Example!.Id, $"{x.Type.Name}.{x.Method.Name}", Kebab(FeatureOf(x.Type, root))))
            .ToList();
    }

    static string FeatureOf(Type type, string root)
    {
        var ns = type.Namespace ?? "";
        var rest = ns.StartsWith(root + ".", StringComparison.Ordinal) ? ns[(root.Length + 1)..] : ns;
        return rest.Split('.')[0];
    }

    static string Kebab(string pascal) => Regex.Replace(pascal, "(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])", "-").ToLowerInvariant();

    static string RepositoryRoot()
    {
        var fromEnvironment = Environment.GetEnvironmentVariable("SPEC_REPOSITORY_ROOT");
        if (!string.IsNullOrEmpty(fromEnvironment)) return fromEnvironment;
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (Directory.Exists(Path.Combine(dir.FullName, ".git")) || File.Exists(Path.Combine(dir.FullName, ".git")))
                return dir.FullName;
        throw new InvalidOperationException("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT");
    }
}
