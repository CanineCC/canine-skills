// The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
// one scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
// scenarios while its spec still has open questions.
//
// A spec is specFolder/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
// open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a Swift Testing
// test in a feature folder of the specs test target (the folder of this file), its display name starting with its
// example id:
//
//     @Test("ORD-1 a paid, unshipped order that is cancelled is refunded in full")
//     func aPaidUnshippedOrderCancelledIsRefundedInFull() { ... }
//
// The feature folder OrderCancellation (or order-cancellation, or order_cancellation) belongs to order-cancellation.md.
// The layout is checked here too: a test in this target without exactly one example id, one outside a feature folder,
// an XCTest import, or a `@testable import` (the specs see only the public entry) fails. Only this test is exempt.
//
// Copy this file into the root of the specs test target (Tests/<Product>Specs/) and set specFolder. The root is
// SPEC_REPOSITORY_ROOT when set, else the nearest folder above this file holding .git. It uses Foundation and Swift
// Testing only.

import Foundation
import Testing

/// The spec folder, from the repository root.
private let specFolder = "docs/specs"
private let idPattern = "[A-Z][A-Z0-9]*-[0-9]+"

@Test("Specs match their examples")
func specsMatchTheirExamples() throws {
    let specs = try readSpecs()
    var problems: [String] = []
    let scenarios = try readScenarios(problems: &problems)

    var byID: [String: [Scenario]] = [:]
    for s in scenarios { byID[s.id, default: []].append(s) }
    for id in byID.keys.sorted() {
        let group = byID[id]!
        if group.count > 1 {
            problems.append(
                "\(id) is proved by \(group.count) scenarios (\(group.map(\.name).joined(separator: ", "))): one example, one scenario")
        }
        for s in group {
            if let home = specs.first(where: { $0.examples.contains(id) }) {
                if home.name != s.feature {
                    problems.append(
                        "\(s.name) proves \(id) from \(home.name).md, but sits in the feature folder for \(s.feature).md")
                }
            } else {
                problems.append("\(s.name) proves \(id), which no spec in \(specFolder) holds")
            }
        }
    }
    for spec in specs {
        let built = scenarios.filter { $0.feature == spec.name }.count
        if !spec.openQuestions.isEmpty && (spec.status == "Agreed" || built > 0) {
            problems.append(
                "\(spec.name).md has open questions (\(spec.openQuestions.joined(separator: "; "))): answer them before it is agreed or built")
        }
        guard spec.status == "Agreed" else { continue }
        for id in spec.examples where byID[id] == nil {
            problems.append("\(id) in \(spec.name).md has no scenario")
        }
    }
    for problem in problems {
        Issue.record(Comment(rawValue: "Specs and scenarios disagree: \(problem)"))
    }
}

private struct Spec {
    let name: String
    let status: String
    let examples: [String]
    let openQuestions: [String]
}

private struct Scenario {
    let id: String
    let name: String
    let feature: String
}

private func readSpecs() throws -> [Spec] {
    let folder = try specRepositoryRoot().appendingPathComponent(specFolder)
    let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        .filter { $0.hasSuffix(".md") }.sorted()
    return try files.map { file in
        let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        var questions: [String] = []
        if let range = text.range(of: "## Open questions") {
            questions = specMatches(#"(?m)^- \[ \] (.+)$"#, String(text[range.lowerBound...]))
                .map { $0[1].trimmingCharacters(in: .whitespaces) }
        }
        return Spec(
            name: String(file.dropLast(3)),
            status: specMatches(#"(?m)^Status:\s*(\w+)"#, text).first?[1] ?? "Agreed",
            examples: specMatches("(?m)^### Example (\(idPattern)):", text).map { $0[1] },
            openQuestions: questions)
    }
}

/// Every Swift Testing test under the folder of this file, with its example id, and the layout breaches.
private func readScenarios(problems: inout [String]) throws -> [Scenario] {
    let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().standardizedFileURL
    let thisFile = URL(fileURLWithPath: #filePath).lastPathComponent
    var scenarios: [Scenario] = []
    guard let walker = FileManager.default.enumerator(at: here, includingPropertiesForKeys: nil) else { return [] }
    var files: [String] = []
    for case let url as URL in walker where url.pathExtension == "swift" {
        files.append(String(url.standardizedFileURL.path.dropFirst(here.path.count + 1)))
    }
    for relative in files.sorted() {
        let source = try String(contentsOf: here.appendingPathComponent(relative), encoding: .utf8)
        let code = withoutComments(source)
        let parts = relative.split(separator: "/").map(String.init)
        let folder = parts.count > 1 ? parts[0] : ""
        if specMatches(#"(?m)^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+XCTest\b"#, code).count > 0 {
            problems.append("\(relative) imports XCTest: write the scenarios as Swift Testing tests, @Test(\"<ID> ...\")")
        }
        if specMatches(#"(?m)^\s*@testable\s+import\s"#, code).count > 0 {
            problems.append("\(relative) has a @testable import: the specs use only the public entry of the system")
        }
        // @Test, its optional arguments, then the function it marks.
        let tests = specMatches(
            #"(?m)^[ \t]*@Test\b(\s*\((?:[^()"]|"(?:[^"\\]|\\.)*"|\((?:[^()]|\([^()]*\))*\))*\))?[^{]*?\bfunc\s+([A-Za-z_]\w*)"#, code)
        for m in tests {
            let function = m[2]
            let name = "\(relative):\(function)"
            if folder.isEmpty && relative == thisFile && function == "specsMatchTheirExamples" { continue }
            let displayName = specMatches(#"^\s*\(\s*"((?:[^"\\]|\\.)*)""#, m[1]).first?[1] ?? ""
            let ids = specMatches("(?<![A-Za-z0-9-])(\(idPattern))(?![A-Za-z0-9-])", displayName).map { $0[1] }
            let leading = specMatches("^(\(idPattern))[ :]", displayName).first?[1]
            if folder.isEmpty {
                problems.append("\(name) is a scenario outside a feature folder: move it into the folder of its spec")
            } else if leading == nil {
                problems.append(
                    "\(name) carries no example id: start its display name with it, @Test(\"ORD-1 <what happens>\")")
            } else if ids.count > 1 {
                problems.append(
                    "\(name) carries \(ids.count) example ids (\(ids.joined(separator: ", "))): one scenario proves one example")
            }
            if !folder.isEmpty, let id = leading {
                scenarios.append(Scenario(id: id, name: name, feature: kebab(folder)))
            }
        }
    }
    return scenarios
}

/// The source with // and /* */ comments blanked out; string literals stay, they hold the display names.
private func withoutComments(_ source: String) -> String {
    var out = ""
    var inString = false
    var i = source.startIndex
    while i < source.endIndex {
        let rest = source[i...]
        if !inString && rest.hasPrefix("//") {
            while i < source.endIndex && source[i] != "\n" { i = source.index(after: i) }
        } else if !inString && rest.hasPrefix("/*") {
            if let end = rest.range(of: "*/") { i = end.upperBound } else { i = source.endIndex }
        } else {
            let c = source[i]
            if c == "\\" && inString {
                out.append(c)
                i = source.index(after: i)
                if i < source.endIndex { out.append(source[i]) }
            } else {
                if c == "\"" { inString.toggle() }
                if c == "\n" { inString = false }
                out.append(c)
            }
            if i < source.endIndex { i = source.index(after: i) }
        }
    }
    return out
}

/// A feature folder's spec name: OrderCancellation, order_cancellation and order-cancellation become order-cancellation;
/// StoppingATest becomes stopping-a-test and HTTPServer http-server.
private func kebab(_ folder: String) -> String {
    let chars = Array(folder)
    var out = ""
    for (i, c) in chars.enumerated() {
        if c.isUppercase && i > 0 {
            let previous = chars[i - 1]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if previous.isLowercase || previous.isNumber || (previous.isUppercase && next?.isLowercase == true) {
                out.append("-")
            }
        }
        out.append(c == "_" ? "-" : Character(c.lowercased()))
    }
    return out
}

private func specMatches(_ pattern: String, _ text: String) -> [[String]] {
    let regex = try! NSRegularExpression(pattern: pattern)
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
        (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }
}

private func specRepositoryRoot() throws -> URL {
    if let root = ProcessInfo.processInfo.environment["SPEC_REPOSITORY_ROOT"], !root.isEmpty {
        return URL(fileURLWithPath: root).standardizedFileURL
    }
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    while dir.path != "/" {
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) {
            return dir.standardizedFileURL
        }
        dir = dir.deletingLastPathComponent()
    }
    throw SpecSetupError(description: "no repository root above this test's folder; set SPEC_REPOSITORY_ROOT")
}

private struct SpecSetupError: Error, CustomStringConvertible {
    let description: String
}
