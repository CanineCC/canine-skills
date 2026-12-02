namespace Specs;

/// <summary>The spec example a scenario proves: <c>[Fact, Example("ORD-1")]</c>. The id is the one after "### Example" in
/// the feature's spec (docs/specs/&lt;feature&gt;.md). Put this file in the specs project and change the namespace to its
/// root namespace.</summary>
[AttributeUsage(AttributeTargets.Method)]
public sealed class ExampleAttribute(string id) : Attribute
{
    public string Id { get; } = id;
}
