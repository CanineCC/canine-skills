using System.Collections.Immutable;
using Architecture.Analyzers;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.Diagnostics;
using Shouldly;
using Xunit;

namespace Architecture.Analyzers.Tests;

/// <summary>The standard ADR "how tests are organised": in the specs project (its assembly name ends in ".Specs"), every
/// test is a scenario with an example id, and every scenario class sits in a feature folder.</summary>
public class SpecsLayoutTests
{
    const string Framework = """
        namespace Xunit { public sealed class FactAttribute : System.Attribute { } public sealed class TheoryAttribute : System.Attribute { } }
        namespace Shop.Specs { [System.AttributeUsage(System.AttributeTargets.Method)] public sealed class ExampleAttribute(string id) : System.Attribute { public string Id { get; } = id; } }
        """;

    [Fact]
    public void A_scenario_with_an_example_id_in_a_feature_folder_is_fine()
    {
        Run("Shop.Specs", """
            namespace Shop.Specs.OrderCancellation;
            public class A_paid_unshipped_order { [Xunit.Fact, Example("ORD-1")] public void When_cancelled_it_is_refunded() { } }
            """).ShouldBeEmpty();
    }

    [Fact]
    public void A_test_without_an_example_id_in_the_specs_project_is_a_compile_error()
    {
        var found = Run("Shop.Specs", """
            namespace Shop.Specs.OrderCancellation;
            public class A_paid_unshipped_order { [Xunit.Theory] public void When_cancelled_it_is_refunded() { } }
            """);
        found.ShouldHaveSingleItem().Id.ShouldBe("ARCH101");
        found[0].Severity.ShouldBe(DiagnosticSeverity.Error);
        found[0].GetMessage().ShouldContain("When_cancelled_it_is_refunded");
    }

    [Fact]
    public void A_scenario_class_outside_a_feature_folder_is_a_compile_error()
    {
        Run("Shop.Specs", """
            namespace Shop.Specs;
            public class A_paid_unshipped_order { [Xunit.Fact, Example("ORD-1")] public void When_cancelled_it_is_refunded() { } }
            """).ShouldHaveSingleItem().Id.ShouldBe("ARCH102");
    }

    [Fact]
    public void The_check_that_specs_match_their_examples_is_not_a_scenario()
    {
        Run("Shop.Specs", """
            namespace Shop.Specs;
            public class SpecsMatchTheirExamplesTests { [Xunit.Fact] public void Every_agreed_example_has_one_scenario() { } }
            """).ShouldBeEmpty();
    }

    [Fact]
    public void Other_test_projects_are_left_alone()
    {
        Run("Shop.Orders.Tests", """
            namespace Shop.Orders.Tests;
            public class OrderTests { [Xunit.Fact] public void Cancelling_refunds() { } }
            """).ShouldBeEmpty();
    }

    static ImmutableArray<Diagnostic> Run(string assembly, string code)
    {
        var trees = new[] { CSharpSyntaxTree.ParseText(Framework, path: "/repo/Framework.cs"), CSharpSyntaxTree.ParseText(code, path: "/repo/Scenario.cs") };
        var references = ((string)AppContext.GetData("TRUSTED_PLATFORM_ASSEMBLIES")!).Split(Path.PathSeparator)
            .Select(p => MetadataReference.CreateFromFile(p));
        var compilation = CSharpCompilation.Create(assembly, trees, references,
            new CSharpCompilationOptions(OutputKind.DynamicallyLinkedLibrary));
        compilation.GetDiagnostics().Where(d => d.Severity == DiagnosticSeverity.Error).ShouldBeEmpty();
        return compilation.WithAnalyzers(ImmutableArray.Create<DiagnosticAnalyzer>(new SpecsLayoutAnalyzer()))
            .GetAnalyzerDiagnosticsAsync().Result;
    }
}
