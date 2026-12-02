package com.example.architecture

import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.exists
import kotlin.io.path.isDirectory
import kotlin.io.path.listDirectoryEntries
import kotlin.io.path.name
import kotlin.io.path.readText
import kotlin.test.assertTrue
import org.junit.jupiter.api.Test

/**
 * Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in
 * [ADR_FOLDER] and its status in any common form ("Status: Accepted", "**Status:** Accepted", a "## Status" heading,
 * a table row "| **Status** | Accepted |", or "status:" in front matter); an ADR whose status cannot be read fails.
 * For an accepted one, takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format, under
 * its file name in the register [REGISTER], of the form "- `kind`: `path` ...", and fails when there are none, a kind
 * is unknown, a path does not exist, or a `review-only` line gives no reason. Proposed and superseded decisions are
 * not checked. Copy this file into the existing test source set, set the package line and [ADR_FOLDER].
 */
class AdrsAreEnforcedTest {

    companion object {
        /** The ADR folder, from the repository root. */
        const val ADR_FOLDER = "docs/adr"

        /** The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines. */
        const val REGISTER = "enforced-by.md"

        private const val MIN_REASON = 20
        private val KINDS = listOf("compile", "analyzer", "architecture-test", "behaviour-test", "review-only")
        private val LINE = Regex("""^- `(?<kind>[a-z-]+)`:\s*(?<rest>.*)$""")
        private val FIRST_PATH = Regex("""^`(?<path>[^`]+)`""")
        private val STATUS_FORMS = listOf(
            """^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}(?<s>[A-Za-z]+)""", // Status: X, **Status:** X, **Status**: X
            """^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}(?<s>[A-Za-z]+)""", // ## Status, then the value on its own line
            """^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}(?<s>[A-Za-z]+)""", // | **Status** | X |
            """\A---\s*$.*?^status:\s*"?(?<s>[A-Za-z]+)""", // front matter
        ).map { Regex(it, setOf(RegexOption.MULTILINE, RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE)) }
    }

    @Test
    fun `every accepted decision names an enforcement that exists`() {
        val root = repositoryRoot()
        val folder = root.resolve(ADR_FOLDER)
        assertTrue(folder.isDirectory(), "no ADR folder at $ADR_FOLDER: set ADR_FOLDER at the top of this test")

        val registerPath = folder.resolve(REGISTER)
        val register = if (registerPath.exists()) registerPath.readText() else ""
        val problems = folder.listDirectoryEntries("*.md").sortedBy { it.name }
            .filter { it.name != REGISTER && !it.name.equals("README.md", ignoreCase = true) }
            .filter { !it.name.lowercase().startsWith("template") }
            .flatMap { problemsOf(it.name, it.readText(), register, root) }

        assertTrue(problems.isEmpty(), "Decisions without a working enforcement:\n" + problems.joinToString("\n"))
    }

    /** What is wrong with one ADR: its status, or its lines under "## Enforced by" or in the register. */
    private fun problemsOf(name: String, text: String, register: String, root: Path): List<String> {
        val status = statusOf(text)
        val lines = section(text, "Enforced by").ifEmpty { section(register, Regex.escape(name)) }
        return when {
            status == null ->
                listOf("$name: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)")
            !status.startsWith("accepted") -> emptyList()
            lines.isEmpty() -> listOf("$name: accepted, but no line under '## Enforced by'")
            else -> lines.mapNotNull { line -> lineProblem(line, root)?.let { "$name: $it" } }
        }
    }

    /** What is wrong with one enforcement line, or null. */
    private fun lineProblem(line: String, root: Path): String? {
        val m = LINE.matchEntire(line) ?: return "'$line' is not '- `kind`: `path` ...'"
        val kind = m.groups["kind"]!!.value
        val rest = m.groups["rest"]!!.value.trim()
        val file = FIRST_PATH.find(rest)?.groups?.get("path")?.value?.replace(Regex("[:#].*$"), "")
        val noReason = rest.length < MIN_REASON || rest.contains("not yet enforced", ignoreCase = true)
        return when {
            kind !in KINDS -> "unknown kind '$kind' (one of ${KINDS.joinToString(", ")})"
            kind == "review-only" && noReason ->
                "review-only needs the reason no check can decide it and what a reviewer looks for"
            kind == "review-only" -> null
            file == null -> "'$kind' names no file or setting in backticks"
            !Files.exists(root.resolve(file)) -> "'$kind' names $file, which does not exist"
            else -> null
        }
    }

    /** The "- " lines under the level-2 heading whose text matches [heading] (a regex). */
    private fun section(text: String, heading: String): List<String> {
        val options = setOf(RegexOption.MULTILINE, RegexOption.DOT_MATCHES_ALL)
        val body = Regex("^## " + heading + """\s*$(?<body>.*?)(?=^## |\z)""", options).find(text)?.groups?.get("body")
        return body?.value.orEmpty().lines().map { it.trimEnd() }.filter { it.startsWith("- ") }
    }

    /** The status in any common form, lower-cased, or null when none can be read. */
    private fun statusOf(text: String): String? =
        STATUS_FORMS.firstNotNullOfOrNull { it.find(text)?.groups?.get("s")?.value?.lowercase() }

    private fun repositoryRoot(): Path =
        System.getenv("ADR_REPOSITORY_ROOT")?.takeIf { it.isNotEmpty() }?.let { Path.of(it) }
            ?: generateSequence(Path.of("").toAbsolutePath()) { it.parent }.firstOrNull { it.resolve(".git").exists() }
            ?: error("no repository root above the test's folder; set ADR_REPOSITORY_ROOT")
}
