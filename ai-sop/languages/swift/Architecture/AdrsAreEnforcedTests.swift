// Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in adrFolder and
// its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
// heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an ADR
// whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted
// ADR kept in its own format, under "## <its file name>" in the register adrFolder/enforced-by.md, of the form
// "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a path does not exist ("path:line" and
// "path#Name" are read as "path"), or a review-only line gives no reason. Proposed and superseded decisions are not
// checked; README.md, template* and the register are not decisions.
//
// Copy this file into a test target of the package at the repository root (Tests/ArchitectureTests/, next to the
// architecture rule) and set adrFolder. The root is ADR_REPOSITORY_ROOT when set, else the nearest folder above this
// file holding .git. It uses Foundation and Swift Testing only.

import Foundation
import Testing

/// The ADR folder, from the repository root.
private let adrFolder = "docs/adr"
/// Holds the enforcement of adopted ADRs whose text stays as it was: "## <file name>" then its lines.
private let adrRegister = "enforced-by.md"
private let adrKinds = ["compile", "analyzer", "architecture-test", "behaviour-test", "review-only"]
private let adrStatusForms = [
    #"(?mi)^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}([A-Za-z]+)"#,  // Status: X, **Status:** X, **Status**: X
    #"(?mi)^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}([A-Za-z]+)"#,  // ## Status, then the value on its own line
    #"(?msi)\A---\s*$.*?^status:\s*"?([A-Za-z]+)"#,  // front matter
    #"(?mi)^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}([A-Za-z]+)"#,  // a table row: | **Status** | Accepted |
]

@Test("Every accepted decision names an enforcement that exists")
func everyAcceptedDecisionNamesAnEnforcementThatExists() throws {
    let root = try adrRepositoryRoot()
    let folder = root.appendingPathComponent(adrFolder)
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
        Issue.record("no ADR folder at \(adrFolder): set adrFolder at the top of this test")
        return
    }
    let register = (try? String(contentsOf: folder.appendingPathComponent(adrRegister), encoding: .utf8)) ?? ""
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".md") }.sorted()

    var problems: [String] = []
    for name in files {
        let lower = name.lowercased()
        if name == adrRegister || lower == "readme.md" || lower.hasPrefix("template") { continue }
        let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        guard let status = statusOf(text) else {
            problems.append("\(name): its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)")
            continue
        }
        if !status.hasPrefix("accepted") { continue }
        var lines = section(text, heading: "Enforced by")
        if lines.isEmpty { lines = section(register, heading: name) }
        if lines.isEmpty {
            problems.append("\(name): accepted, but no line under '## Enforced by'")
            continue
        }
        for line in lines {
            guard let m = adrMatch(#"^- `([a-z-]+)`:\s*(.*)$"#, line) else {
                problems.append("\(name): '\(line)' is not '- `kind`: `path` ...'")
                continue
            }
            let kind = m[1]
            let rest = m[2].trimmingCharacters(in: .whitespaces)
            guard adrKinds.contains(kind) else {
                problems.append("\(name): unknown kind '\(kind)' (one of \(adrKinds.joined(separator: ", ")))")
                continue
            }
            if kind == "review-only" {
                if rest.count < 20 || rest.lowercased().contains("not yet enforced") {
                    problems.append(
                        "\(name): review-only needs the reason no check can decide it and what a reviewer looks for")
                }
                continue
            }
            guard let path = adrMatch("^`([^`]+)`", rest) else {
                problems.append("\(name): '\(kind)' names no file or setting in backticks")
                continue
            }
            let file = path[1].replacingOccurrences(of: "[:#].*$", with: "", options: .regularExpression)
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(file).path) {
                problems.append("\(name): '\(kind)' names \(file), which does not exist")
            }
        }
    }
    for problem in problems {
        Issue.record(Comment(rawValue: "Decision without a working enforcement: \(problem)"))
    }
}

/// The "- " lines under the level-2 heading "## <heading>", up to the next level-2 heading.
private func section(_ text: String, heading: String) -> [String] {
    var out: [String] = []
    var inside = false
    for raw in text.components(separatedBy: "\n") {
        let line = raw.replacingOccurrences(of: "[ \t\r]+$", with: "", options: .regularExpression)
        if line.hasPrefix("## ") {
            inside = line.dropFirst(3).trimmingCharacters(in: .whitespaces) == heading
            continue
        }
        if inside && line.hasPrefix("- ") { out.append(line) }
    }
    return out
}

/// The status in any common form, lower-cased, and nil when none can be read.
private func statusOf(_ text: String) -> String? {
    for form in adrStatusForms {
        if let m = adrMatch(form, text) { return m[1].lowercased() }
    }
    return nil
}

private func adrMatch(_ pattern: String, _ text: String) -> [String]? {
    let regex = try! NSRegularExpression(pattern: pattern)
    guard let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
    return (0..<m.numberOfRanges).map { i in
        Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
    }
}

private func adrRepositoryRoot() throws -> URL {
    if let root = ProcessInfo.processInfo.environment["ADR_REPOSITORY_ROOT"], !root.isEmpty {
        return URL(fileURLWithPath: root).standardizedFileURL
    }
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    while dir.path != "/" {
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) {
            return dir.standardizedFileURL
        }
        dir = dir.deletingLastPathComponent()
    }
    throw AdrSetupError(description: "no repository root above this test's folder; set ADR_REPOSITORY_ROOT")
}

private struct AdrSetupError: Error, CustomStringConvertible {
    let description: String
}
