// The architecture decisions as a test: "files under path P (or in module M) must not use X". The decisions are lines
// in architecture-rules.txt at the repository root, each naming its ADR after '#':
//
//     forbid path:Sources/Domain/ -> Store                       # ADR-0002 the domain depends on nothing outward
//     forbid module:Domain -> Foundation.URLSession              # ADR-0004 the domain never goes to the network
//
// path: matches files by their path from the repository root; module: by the module (SwiftPM target) the file belongs
// to, the folder right under Sources/, Tests/ or Plugins/ of the nearest folder holding Package.swift. The right-hand
// side is a module, or a module and a type in it:
//   - Store: the file imports Store or a submodule of it, in any form (`import Store`, `@testable import Store`,
//     `internal import Store`, `import struct Store.Row`, an import inside `#if canImport(Store)`);
//   - Foundation.URLSession: the file imports Foundation and names URLSession in its code (comments and string
//     literals are not code), or spells Foundation.URLSession out.
// Test files count; generated files (a "// Code generated ... DO NOT EDIT." line) do not.
//
// A breach is reported with its file and line:
//
//     ARCH001 Sources/Domain/Order.swift:3 must not use Store (ADR-0002 ...; rule 'forbid path:Sources/Domain/ -> Store')
//
// Today's known breaches are lines in architecture-exceptions.txt, one per file and right-hand side
// (Sources/Domain/Legacy.swift -> Store). An exception covers that file and that module or type only: another one used
// by that file, or the same one in another file, still fails. An exception that matches nothing any more is ARCH002,
// so the list can only shrink. A line that cannot be read, or a rule that names no ADR, is ARCH003.
//
// The same file holds a second test: every @diagnose exemption of a compiler warning is listed in
// diagnose-exemptions.txt (see everyCompilerWarningExemptionIsListed below).
//
// Copy this file into a test target of the package at the repository root (Tests/ArchitectureTests/, with
// `.testTarget(name: "ArchitectureTests")` in Package.swift; it needs no dependency). It uses Foundation and Swift
// Testing only. The root is ARCHITECTURE_REPOSITORY_ROOT when set, else the nearest folder above this file holding .git.
// Folders starting with '.' (.build, .swiftpm, .git), and Pods, Carthage, DerivedData and node_modules, are skipped.

import Foundation
import Testing

@Test("Every file keeps the architecture decisions")
func everyFileKeepsTheArchitectureDecisions() throws {
    let root = try architectureRepositoryRoot()
    var problems: [String] = []
    let rules = readArchitectureRules(root: root, problems: &problems)
    var exceptions = readArchitectureExceptions(root: root, problems: &problems)

    for file in swiftFiles(under: root) where !rules.isEmpty {
        let relative = String(file.path.dropFirst(root.path.count + 1))
        let module = moduleOf(relative, root: root)
        let applying = rules.filter { rule in
            rule.byModule ? module == rule.from : relative.hasPrefix(rule.from)
        }
        if applying.isEmpty { continue }
        guard let source = try? String(contentsOf: file, encoding: .utf8) else {
            problems.append("ARCH003 \(relative) cannot be read as UTF-8, so no rule can be checked in it")
            continue
        }
        if firstMatch(#"(?m)^// Code generated .* DO NOT EDIT\.$"#, source) != nil { continue }
        let code = codeOnly(source)
        let imports = importsOf(code)
        for rule in applying {
            for line in uses(of: rule.target, code: code, imports: imports) {
                if let index = exceptions.firstIndex(where: { $0.file == relative && $0.target == rule.target }) {
                    exceptions[index].used = true
                    continue
                }
                problems.append(
                    "ARCH001 \(relative):\(line) must not use \(rule.target) (\(rule.adr); rule '\(rule.text)'). "
                        + "Fix the dependency; do not add an exception to make the test pass.")
            }
        }
    }
    for exception in exceptions where !exception.used {
        problems.append(
            "ARCH002 The exception '\(exception.file) -> \(exception.target)' matches nothing any more: "
                + "remove it from architecture-exceptions.txt so the list only shrinks")
    }
    for problem in problems.sorted() {
        Issue.record(Comment(rawValue: problem))
    }
}

// Every `@diagnose(<group>, as: ...)` (a compiler warning exempted on one declaration) is listed in
// diagnose-exemptions.txt at the repository root, one line per annotation, with its reason:
//
//     Sources/Importer/Legacy.swift -> DeprecatedDeclaration   # ADR-0006 the importer calls findByName until it is replaced
//
// An annotation the list does not hold is DIAG001; a line that matches no annotation any more is DIAG002, so the list
// can only shrink; a line that cannot be read or gives no reason after '#' is DIAG003. Two annotations of one group in
// one file need two lines.
@Test("Every compiler warning exemption is listed")
func everyCompilerWarningExemptionIsListed() throws {
    let root = try architectureRepositoryRoot()
    var problems: [String] = []
    var listed: [String: Int] = [:]
    let listFile = "diagnose-exemptions.txt"
    if let text = try? String(contentsOf: root.appendingPathComponent(listFile), encoding: .utf8) {
        for line in contentLines(text) {
            guard let m = wholeMatch(#"(\S+)\s*->\s*([A-Za-z]\w*)\s*(?:#\s*(.*\S))?\s*"#, line), !m[3].isEmpty else {
                problems.append(
                    "DIAG003 '\(line)' is not an exemption: write '<file from the repository root> -> <group>  # ADR-<n> or the reason'")
                continue
            }
            listed["\(m[1]) -> \(m[2])", default: 0] += 1
        }
    }
    var found: [String: [Int]] = [:]
    for file in swiftFiles(under: root) {
        guard let source = try? String(contentsOf: file, encoding: .utf8), source.contains("@diagnose") else { continue }
        if firstMatch(#"(?m)^// Code generated .* DO NOT EDIT\.$"#, source) != nil { continue }
        let relative = String(file.path.dropFirst(root.path.count + 1))
        for (index, line) in codeOnly(source).components(separatedBy: "\n").enumerated() {
            if let m = firstMatch(#"@diagnose\s*\(\s*([A-Za-z]\w*)"#, line) {
                found["\(relative) -> \(m[1])", default: []].append(index + 1)
            }
        }
    }
    for (key, lines) in found {
        let allowed = listed[key] ?? 0
        for line in lines.dropFirst(allowed) {
            let parts = key.components(separatedBy: " -> ")
            problems.append(
                "DIAG001 \(parts[0]):\(line) exempts the warning group \(parts[1]) with @diagnose, which \(listFile) does not hold: "
                    + "fix the warning; do not add a line to make the test pass")
        }
    }
    for (key, count) in listed where count > (found[key]?.count ?? 0) {
        problems.append(
            "DIAG002 The exemption '\(key)' matches no @diagnose any more: remove it from \(listFile) so the list only shrinks")
    }
    for problem in problems.sorted() {
        Issue.record(Comment(rawValue: problem))
    }
}

private struct ArchitectureRule {
    let byModule: Bool
    let from: String
    let target: String
    let adr: String
    let text: String
}

private struct ArchitectureException {
    let file: String
    let target: String
    var used = false
}

private func readArchitectureRules(root: URL, problems: inout [String]) -> [ArchitectureRule] {
    guard let text = try? String(contentsOf: root.appendingPathComponent("architecture-rules.txt"), encoding: .utf8)
    else {
        problems.append("ARCH003 no architecture-rules.txt at the repository root \(root.path)")
        return []
    }
    var rules: [ArchitectureRule] = []
    for line in contentLines(text) {
        guard let m = wholeMatch(#"forbid\s+(path|module):(\S+)\s*->\s*(\S+)\s*(?:#\s*(.*\S))?\s*"#, line) else {
            problems.append(
                "ARCH003 '\(line)' is not a rule: write 'forbid path:<folder/> -> <Module or Module.Type>  # ADR-<n> <why>' "
                    + "or 'forbid module:<Module> -> ...'")
            continue
        }
        guard m[4].uppercased().contains("ADR") else {
            problems.append("ARCH003 '\(line)' names no ADR after '#': every rule says which decision it enforces")
            continue
        }
        rules.append(ArchitectureRule(
            byModule: m[1] == "module", from: m[2], target: m[3], adr: m[4], text: "forbid \(m[1]):\(m[2]) -> \(m[3])"))
    }
    return rules
}

private func readArchitectureExceptions(root: URL, problems: inout [String]) -> [ArchitectureException] {
    guard let text = try? String(
        contentsOf: root.appendingPathComponent("architecture-exceptions.txt"), encoding: .utf8)
    else { return [] }
    var exceptions: [ArchitectureException] = []
    for line in contentLines(text) {
        guard let m = wholeMatch(#"(\S+)\s*->\s*(\S+)\s*(?:#.*)?"#, line) else {
            problems.append(
                "ARCH003 '\(line)' is not an exception: write '<file from the repository root> -> <Module or Module.Type it uses>'")
            continue
        }
        exceptions.append(ArchitectureException(file: m[1], target: m[2]))
    }
    return exceptions
}

/// The lines of `code` that use `target`: for a module, its import lines; for Module.Type, the lines naming the type in a
/// file that imports the module, and the lines spelling Module.Type out.
private func uses(of target: String, code: String, imports: [(module: String, line: Int)]) -> [Int] {
    let parts = target.split(separator: ".", maxSplits: 1).map(String.init)
    let module = parts[0]
    let importLines = imports.filter { $0.module == module }.map(\.line)
    guard parts.count == 2 else { return importLines }
    let type = NSRegularExpression.escapedPattern(for: parts[1])
    let qualified = NSRegularExpression.escapedPattern(for: target)
    var found: Set<Int> = []
    for (index, line) in code.components(separatedBy: "\n").enumerated() {
        if firstMatch(#"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s"#, line) != nil {
            continue
        }
        if firstMatch("(?<![\\w.])\(qualified)\\b", line) != nil
            || (!importLines.isEmpty && firstMatch("(?<![\\w.])\(type)\\b", line) != nil) {
            found.insert(index + 1)
        }
    }
    return found.sorted()
}

/// The modules a file imports, with the line of each import (top module of a submodule or declaration import).
private func importsOf(_ code: String) -> [(module: String, line: Int)] {
    var result: [(module: String, line: Int)] = []
    for (index, line) in code.components(separatedBy: "\n").enumerated() {
        if let m = firstMatch(
            #"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?([A-Za-z_]\w*)"#,
            line)
        {
            result.append((m[1], index + 1))
        }
    }
    return result
}

/// The source with comments and string literals blanked out (newlines kept, so line numbers stay right).
private func codeOnly(_ source: String) -> String {
    let chars = Array(source)
    var out: [Character] = []
    out.reserveCapacity(chars.count)
    var i = 0
    func blank(_ c: Character) { out.append(c == "\n" ? "\n" : " ") }
    func at(_ s: String, _ k: Int) -> Bool {
        let p = Array(s)
        return k + p.count <= chars.count && Array(chars[k..<k + p.count]) == p
    }
    while i < chars.count {
        if at("//", i) {
            while i < chars.count && chars[i] != "\n" { blank(chars[i]); i += 1 }
        } else if at("/*", i) {
            var depth = 0
            repeat {
                if at("/*", i) { depth += 1; blank(chars[i]); blank(chars[i + 1]); i += 2 }
                else if at("*/", i) { depth -= 1; blank(chars[i]); blank(chars[i + 1]); i += 2 }
                else { blank(chars[i]); i += 1 }
            } while depth > 0 && i < chars.count
        } else if chars[i] == "\"" || (chars[i] == "#" && (at("#\"", i) || at("##", i))) {
            var hashes = 0
            while i < chars.count && chars[i] == "#" { hashes += 1; out.append(" "); i += 1 }
            guard i < chars.count, chars[i] == "\"" else { continue }
            let multi = at("\"\"\"", i)
            let quote = multi ? "\"\"\"" : "\""
            let close = quote + String(repeating: "#", count: hashes)
            for _ in 0..<quote.count { out.append(" "); i += 1 }
            while i < chars.count && !at(close, i) {
                if hashes == 0 && chars[i] == "\\" && i + 1 < chars.count { blank(chars[i]); blank(chars[i + 1]); i += 2 }
                else if !multi && chars[i] == "\n" { break }
                else { blank(chars[i]); i += 1 }
            }
            if at(close, i) { for _ in 0..<close.count { out.append(" "); i += 1 } }
        } else {
            out.append(chars[i]); i += 1
        }
    }
    return String(out)
}

/// The module (SwiftPM target) of a file: the folder right under Sources/, Tests/ or Plugins/ of its nearest package.
private func moduleOf(_ relative: String, root: URL) -> String {
    var parts = relative.split(separator: "/").map(String.init)
    parts.removeLast()
    while !parts.isEmpty {
        let package = root.appendingPathComponent(parts.joined(separator: "/")).appendingPathComponent("Package.swift")
        if FileManager.default.fileExists(atPath: package.path) { break }
        parts.removeLast()
    }
    let rest = relative.split(separator: "/").map(String.init).dropFirst(parts.count)
    guard rest.count >= 3, ["Sources", "Tests", "Plugins"].contains(rest[rest.startIndex]) else { return "" }
    return rest[rest.startIndex + 1]
}

private func swiftFiles(under root: URL) -> [URL] {
    let skipped: Set<String> = ["Pods", "Carthage", "DerivedData", "node_modules"]
    var files: [URL] = []
    guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
        return []
    }
    for case let url as URL in walker {
        let name = url.lastPathComponent
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            if name.hasPrefix(".") || skipped.contains(name) { walker.skipDescendants() }
        } else if name.hasSuffix(".swift") {
            files.append(url.standardizedFileURL)
        }
    }
    return files.sorted { $0.path < $1.path }
}

private func contentLines(_ text: String) -> [String] {
    text.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
}

private func architectureRepositoryRoot() throws -> URL {
    if let root = ProcessInfo.processInfo.environment["ARCHITECTURE_REPOSITORY_ROOT"], !root.isEmpty {
        return URL(fileURLWithPath: root).standardizedFileURL
    }
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    while dir.path != "/" {
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) {
            return dir.standardizedFileURL
        }
        dir = dir.deletingLastPathComponent()
    }
    throw ArchitectureSetupError("no repository root above this test's folder; set ARCHITECTURE_REPOSITORY_ROOT")
}

private struct ArchitectureSetupError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The groups of the first match of `pattern` in `text` (group 0 is the whole match; a group that did not take part is "").
private func firstMatch(_ pattern: String, _ text: String) -> [String]? {
    let regex = try! NSRegularExpression(pattern: pattern)
    guard let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
    return (0..<m.numberOfRanges).map { i in
        Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
    }
}

private func wholeMatch(_ pattern: String, _ text: String) -> [String]? {
    firstMatch("^(?:\(pattern))$", text)
}
