using System.Collections.Immutable;
using System.Text;
using Architecture.Analyzers;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.Diagnostics;
using Microsoft.CodeAnalysis.Text;
using Shouldly;
using Xunit;

namespace Architecture.Analyzers.Tests;

public class ForbiddenDependencyTests
{
    const string Root = "/repo/";

    const string Persistence = """
        namespace Storage.Query { public class Query { public Query Where(string c) => this; } }
        """;

    const string ModelUsingPersistence = """
        namespace App;
        public class Member { public Storage.Query.Query Find() => new Storage.Query.Query().Where("id"); }
        """;

    [Fact]
    public void A_file_under_a_forbidden_path_that_uses_the_forbidden_namespace_is_a_compile_error_naming_the_ADR()
    {
        var found = Run(
            rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004 models know no persistence",
            exceptions: "",
            ("App/Models/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence));

        found.ShouldNotBeEmpty();
        found.ShouldAllBe(d => d.Id == "ARCH001" && d.Severity == DiagnosticSeverity.Error);
        found[0].GetMessage().ShouldContain("ADR-0004");
        found[0].GetMessage().ShouldContain("Storage.Query.Query");
    }

    [Fact]
    public void The_same_use_outside_the_forbidden_path_is_allowed()
    {
        Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "",
            ("App/Services/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence)).ShouldBeEmpty();
    }

    [Fact]
    public void A_namespace_rule_holds_whatever_folder_the_file_is_in()
    {
        var found = Run(rules: "forbid ns:App -> Storage.Query   # ADR-0004",
            exceptions: "",
            ("anywhere/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence));
        found.ShouldContain(d => d.Id == "ARCH001");
        found.First(d => d.Id == "ARCH001").GetMessage()
            .ShouldStartWith("anywhere/Member.cs must not use Storage.Query.Query", Case.Sensitive,
                "every message starts '<file> must not use <type>', the exception line's two halves, so a baseline can be made from the build output");
    }

    [Fact]
    public void A_using_directive_alone_is_not_a_use()
    {
        Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "",
            ("App/Models/Member.cs", "using Storage.Query;\nnamespace App; public class Member { }"),
            ("Lib/Query.cs", Persistence)).ShouldBeEmpty();
    }

    [Fact]
    public void A_listed_exception_is_allowed_but_only_for_that_file_and_type()
    {
        Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "App/Models/Member.cs -> Storage.Query.Query",
            ("App/Models/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence)).ShouldBeEmpty();

        var other = Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "App/Models/Member.cs -> Storage.Query.Query",
            ("App/Models/Member.cs", ModelUsingPersistence), ("App/Models/Group.cs", ModelUsingPersistence.Replace("Member", "Group")),
            ("Lib/Query.cs", Persistence));
        other.ShouldContain(d => d.Id == "ARCH001" && d.Location.SourceTree!.FilePath.EndsWith("Group.cs"));
    }

    [Fact]
    public void An_exception_that_no_longer_matches_anything_is_an_error_so_the_list_only_shrinks()
    {
        var found = Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "App/Models/Member.cs -> Storage.Query.Query",
            ("App/Models/Member.cs", "namespace App; public class Member { }"), ("Lib/Query.cs", Persistence));
        found.ShouldHaveSingleItem().Id.ShouldBe("ARCH002");
    }

    [Fact]
    public void An_exception_for_a_file_of_another_project_is_left_to_that_project()
    {
        Run(rules: "forbid path:App/Models/ -> Storage.Query   # ADR-0004",
            exceptions: "Other/Models/Member.cs -> Storage.Query.Query",
            ("App/Models/Member.cs", "namespace App; public class Member { }"), ("Lib/Query.cs", Persistence)).ShouldBeEmpty();
    }

    [Fact]
    public void A_rule_line_that_cannot_be_read_is_an_error_not_a_silently_missing_rule()
    {
        Run(rules: "forbid App/Models -> Storage.Query",
            exceptions: "",
            ("App/Models/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence))
            .ShouldContain(d => d.Id == "ARCH003");
    }

    [Fact]
    public void A_rule_without_an_ADR_reference_is_an_error()
    {
        Run(rules: "forbid path:App/Models/ -> Storage.Query",
            exceptions: "",
            ("App/Models/Member.cs", ModelUsingPersistence), ("Lib/Query.cs", Persistence))
            .ShouldContain(d => d.Id == "ARCH003");
    }

    static ImmutableArray<Diagnostic> Run(string rules, string exceptions, params (string Path, string Code)[] files)
    {
        var trees = files.Select(f => CSharpSyntaxTree.ParseText(f.Code, path: Root + f.Path)).ToArray();
        var references = ((string)AppContext.GetData("TRUSTED_PLATFORM_ASSEMBLIES")!).Split(Path.PathSeparator)
            .Select(p => MetadataReference.CreateFromFile(p));
        var compilation = CSharpCompilation.Create("App", trees, references,
            new CSharpCompilationOptions(OutputKind.DynamicallyLinkedLibrary));
        compilation.GetDiagnostics().Where(d => d.Severity == DiagnosticSeverity.Error).ShouldBeEmpty();
        var additional = ImmutableArray.Create<AdditionalText>(
            new Text(Root + "architecture-rules.txt", rules), new Text(Root + "architecture-exceptions.txt", exceptions));
        return compilation
            .WithAnalyzers(ImmutableArray.Create<DiagnosticAnalyzer>(new ForbiddenDependencyAnalyzer()),
                new AnalyzerOptions(additional))
            .GetAnalyzerDiagnosticsAsync().Result;
    }

    sealed class Text(string path, string content) : AdditionalText
    {
        public override string Path => path;
        public override SourceText GetText(CancellationToken cancellationToken = default) => SourceText.From(content, Encoding.UTF8);
    }
}
