using System;
using System.Collections.Immutable;
using System.Linq;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.Diagnostics;

namespace Architecture.Analyzers;

/// <summary>
/// The standard decision "how tests are organised", in the specs project (the one whose assembly name ends in
/// <c>.Specs</c>): a feature is a folder, a background is a class, a scenario is a method. ARCH101: a test method
/// (<c>[Fact]</c> or <c>[Theory]</c>) without <c>[Example("ID")]</c>, so it cannot be traced to the spec example it proves.
/// ARCH102: a class with tests directly in the project's root namespace, outside any feature folder.
/// The one class that is not a scenario, <c>SpecsMatchTheirExamplesTests</c> (it checks that specs and scenarios agree), is
/// exempt by its exact name.
/// </summary>
[DiagnosticAnalyzer(LanguageNames.CSharp)]
public sealed class SpecsLayoutAnalyzer : DiagnosticAnalyzer
{
    static readonly DiagnosticDescriptor NoExample = new(
        "ARCH101", "Scenario without an example id",
        "{0} is a test in the specs project without [Example(\"<id>\")]: every scenario proves one example of a spec",
        "Architecture", DiagnosticSeverity.Error, isEnabledByDefault: true);

    static readonly DiagnosticDescriptor NoFeature = new(
        "ARCH102", "Scenario outside a feature folder",
        "{0} holds scenarios but is in {1}, not in a feature folder: put it in <project>/<Feature>/",
        "Architecture", DiagnosticSeverity.Error, isEnabledByDefault: true);

    const string MetaCheck = "SpecsMatchTheirExamplesTests";

    public override ImmutableArray<DiagnosticDescriptor> SupportedDiagnostics => ImmutableArray.Create(NoExample, NoFeature);

    public override void Initialize(AnalysisContext context)
    {
        context.ConfigureGeneratedCodeAnalysis(GeneratedCodeAnalysisFlags.None);
        context.EnableConcurrentExecution();
        context.RegisterCompilationStartAction(start =>
        {
            var assembly = start.Compilation.AssemblyName ?? "";
            if (!assembly.EndsWith(".Specs", StringComparison.Ordinal)) return;

            start.RegisterSymbolAction(symbol =>
            {
                var type = (INamedTypeSymbol)symbol.Symbol;
                if (type.Name == MetaCheck) return;
                var tests = type.GetMembers().OfType<IMethodSymbol>().Where(IsTest).ToList();
                if (tests.Count == 0) return;
                foreach (var test in tests.Where(t => !t.GetAttributes().Any(a => Named(a, "ExampleAttribute"))))
                    symbol.ReportDiagnostic(Diagnostic.Create(NoExample, test.Locations.FirstOrDefault(), $"{type.Name}.{test.Name}"));
                var ns = type.ContainingNamespace.ToDisplayString();
                if (!ns.StartsWith(assembly + ".", StringComparison.Ordinal))
                    symbol.ReportDiagnostic(Diagnostic.Create(NoFeature, type.Locations.FirstOrDefault(), type.Name, ns));
            }, SymbolKind.NamedType);
        });
    }

    static bool IsTest(IMethodSymbol method) =>
        method.GetAttributes().Any(a => Named(a, "FactAttribute") || Named(a, "TheoryAttribute"));

    static bool Named(AttributeData attribute, string name) => attribute.AttributeClass?.Name == name;
}
