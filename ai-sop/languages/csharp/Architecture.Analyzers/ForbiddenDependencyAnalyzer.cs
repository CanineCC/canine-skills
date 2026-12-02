using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using Microsoft.CodeAnalysis.Diagnostics;
using Microsoft.CodeAnalysis.Text;

namespace Architecture.Analyzers;

/// <summary>
/// Makes a breach of an architecture decision a compile error. The decisions are lines in <c>architecture-rules.txt</c> at the
/// repository root:
/// <code>
/// forbid path:src/App/Models/ -> SqlKata        # ADR-0004 models know nothing about persistence
/// forbid ns:App.Domain -> App.Infrastructure    # ADR-0002 the domain depends on nothing outward
/// </code>
/// <c>path:</c> matches files by their path from the repository root; <c>ns:</c> by the namespace they declare. The right-hand side
/// is a namespace or a type: any use of a type in it (a declaration, a call, a construction) is ARCH001. A using directive alone is
/// not a use. Every rule names its ADR after <c>#</c>.
/// Today's known breaches are lines in <c>architecture-exceptions.txt</c>, one per file and type
/// (<c>src/App/Models/Member.cs -> SqlKata.Query</c>). An exception that matches nothing any more is ARCH002, so the list can only
/// shrink. A line that cannot be read is ARCH003: a rule that silently does not apply is worse than none.
/// </summary>
[DiagnosticAnalyzer(LanguageNames.CSharp)]
public sealed class ForbiddenDependencyAnalyzer : DiagnosticAnalyzer
{
    public const string RulesFile = "architecture-rules.txt";
    public const string ExceptionsFile = "architecture-exceptions.txt";

    static readonly DiagnosticDescriptor Forbidden = new(
        "ARCH001", "Forbidden dependency",
        "{0} must not use {1} ({2}; rule '{3}'). Fix the dependency; do not add an exception to make the build pass.",
        "Architecture", DiagnosticSeverity.Error, isEnabledByDefault: true);

    static readonly DiagnosticDescriptor StaleException = new(
        "ARCH002", "Exception no longer needed",
        "The exception '{0}' matches nothing any more: remove it from " + ExceptionsFile + " so the list only shrinks",
        "Architecture", DiagnosticSeverity.Error, isEnabledByDefault: true, customTags: WellKnownDiagnosticTags.CompilationEnd);

    static readonly DiagnosticDescriptor Unreadable = new(
        "ARCH003", "Architecture rule cannot be read",
        "{0}",
        "Architecture", DiagnosticSeverity.Error, isEnabledByDefault: true);

    static readonly Regex RuleLine = new(@"^forbid\s+(path|ns):(\S+)\s*->\s*(\S+)\s*#\s*(.*\S)\s*$", RegexOptions.Compiled);
    static readonly Regex ExceptionLine = new(@"^(\S+)\s*->\s*(\S+)\s*(#.*)?$", RegexOptions.Compiled);

    static readonly SymbolDisplayFormat FullName = new(
        typeQualificationStyle: SymbolDisplayTypeQualificationStyle.NameAndContainingTypesAndNamespaces);

    public override ImmutableArray<DiagnosticDescriptor> SupportedDiagnostics => ImmutableArray.Create(Forbidden, StaleException, Unreadable);

    public override void Initialize(AnalysisContext context)
    {
        context.ConfigureGeneratedCodeAnalysis(GeneratedCodeAnalysisFlags.None);
        context.EnableConcurrentExecution();
        context.RegisterCompilationStartAction(start =>
        {
            var rulesText = start.Options.AdditionalFiles.FirstOrDefault(f => Path.GetFileName(f.Path) == RulesFile);
            if (rulesText is null) return;
            var root = Normalise(Path.GetDirectoryName(rulesText.Path) ?? "").TrimEnd('/') + "/";
            var problems = new List<Diagnostic>();
            var rules = ReadRules(rulesText, problems);
            var exceptionsText = start.Options.AdditionalFiles.FirstOrDefault(f => Path.GetFileName(f.Path) == ExceptionsFile);
            var exceptions = exceptionsText is null ? new List<Exception>() : ReadExceptions(exceptionsText, problems);
            var used = new ConcurrentDictionary<Exception, bool>();
            var exceptionSet = new HashSet<(string, string)>(exceptions.Select(e => (e.File, e.Type)));

            start.RegisterCompilationEndAction(end =>
            {
                foreach (var problem in problems) end.ReportDiagnostic(problem);
                var filesHere = new HashSet<string>(end.Compilation.SyntaxTrees.Select(t => Relative(t.FilePath, root)));
                foreach (var e in exceptions.Where(e => filesHere.Contains(e.File) && !used.ContainsKey(e)))
                    end.ReportDiagnostic(Diagnostic.Create(StaleException, e.Location, $"{e.File} -> {e.Type}"));
            });

            start.RegisterSyntaxNodeAction(node =>
            {
                if (rules.Count == 0 || IsUsingOrNamespaceName(node.Node)) return;
                var type = UsedType(node.SemanticModel.GetSymbolInfo(node.Node, node.CancellationToken));
                if (type is null) return;
                var typeName = type.ToDisplayString(FullName);
                var file = Relative(node.Node.SyntaxTree.FilePath, root);
                var declaredIn = string.Join(".", node.Node.Ancestors().OfType<BaseNamespaceDeclarationSyntax>().Reverse().Select(d => d.Name.ToString()));
                foreach (var rule in rules)
                {
                    if (!rule.Covers(file, declaredIn) || !Within(typeName, rule.Target)) continue;
                    if (exceptionSet.Contains((file, typeName)))
                    {
                        foreach (var e in exceptions.Where(e => e.File == file && e.Type == typeName)) used.TryAdd(e, true);
                        continue;
                    }
                    node.ReportDiagnostic(Diagnostic.Create(Forbidden, node.Node.GetLocation(), file, typeName, rule.Adr, rule.Text));
                }
            }, SyntaxKind.IdentifierName, SyntaxKind.GenericName);
        });
    }

    /// <summary>A name inside a using directive or a namespace declaration's own name declares nothing used.</summary>
    static bool IsUsingOrNamespaceName(SyntaxNode node) =>
        node.Ancestors().Any(a => a is UsingDirectiveSyntax
            || (a is BaseNamespaceDeclarationSyntax ns && ns.Name.Span.Contains(node.Span)));

    /// <summary>The type a name refers to: the type itself, or the type that declares the member it calls or reads.</summary>
    static INamedTypeSymbol? UsedType(SymbolInfo info)
    {
        var symbol = info.Symbol ?? info.CandidateSymbols.FirstOrDefault();
        return symbol switch
        {
            INamedTypeSymbol t => t.OriginalDefinition,
            IMethodSymbol { ReducedFrom: { } ext } => ext.ContainingType,
            IMethodSymbol m when m.MethodKind == MethodKind.Constructor => m.ContainingType?.OriginalDefinition,
            IMethodSymbol or IPropertySymbol or IFieldSymbol or IEventSymbol => symbol.ContainingType?.OriginalDefinition,
            _ => null,
        };
    }

    static bool Within(string typeName, string target) =>
        typeName == target || typeName.StartsWith(target + ".", StringComparison.Ordinal);

    static string Normalise(string path) => path.Replace('\\', '/');

    static string Relative(string path, string root)
    {
        var p = Normalise(path);
        return p.StartsWith(root, StringComparison.Ordinal) ? p.Substring(root.Length) : p;
    }

    static List<Rule> ReadRules(AdditionalText file, List<Diagnostic> problems)
    {
        var rules = new List<Rule>();
        foreach (var (line, location) in Lines(file))
        {
            var m = RuleLine.Match(line);
            if (!m.Success)
                problems.Add(Diagnostic.Create(Unreadable, location,
                    $"'{line}' is not a rule: write 'forbid path:<folder/> -> <namespace or type>  # ADR-<n> <why>' or 'forbid ns:<namespace> -> …'"));
            else if (m.Groups[4].Value.IndexOf("ADR", StringComparison.OrdinalIgnoreCase) < 0)
                problems.Add(Diagnostic.Create(Unreadable, location, $"'{line}' names no ADR after '#': every rule says which decision it enforces"));
            else
                rules.Add(new Rule(m.Groups[1].Value, m.Groups[2].Value, m.Groups[3].Value, m.Groups[4].Value));
        }
        return rules;
    }

    static List<Exception> ReadExceptions(AdditionalText file, List<Diagnostic> problems)
    {
        var exceptions = new List<Exception>();
        foreach (var (line, location) in Lines(file))
        {
            var m = ExceptionLine.Match(line);
            if (m.Success) exceptions.Add(new Exception(m.Groups[1].Value, m.Groups[2].Value, location));
            else problems.Add(Diagnostic.Create(Unreadable, location, $"'{line}' is not an exception: write '<file from the repository root> -> <full type name>'"));
        }
        return exceptions;
    }

    static IEnumerable<(string Line, Location Location)> Lines(AdditionalText file)
    {
        var text = file.GetText();
        if (text is null) yield break;
        foreach (var line in text.Lines)
        {
            var content = line.ToString().Trim();
            if (content.Length == 0 || content.StartsWith("#", StringComparison.Ordinal)) continue;
            yield return (content, Location.Create(file.Path, line.Span, text.Lines.GetLinePositionSpan(line.Span)));
        }
    }

    // Classes, not records: an analyzer targets netstandard2.0, which has no init-only setters.
    sealed class Rule(string kind, string from, string target, string adr)
    {
        public string Kind { get; } = kind;
        public string Target { get; } = target;
        public string Adr { get; } = adr;
        public string Text { get; } = $"{kind}:{from} -> {target}";

        public bool Covers(string file, string declaredIn) => Kind == "path"
            ? file.StartsWith(from, StringComparison.Ordinal)
            : declaredIn == from || declaredIn.StartsWith(from + ".", StringComparison.Ordinal);
    }

    sealed class Exception(string file, string type, Location location)
    {
        public string File { get; } = file;
        public string Type { get; } = type;
        public Location Location { get; } = location;
    }
}
