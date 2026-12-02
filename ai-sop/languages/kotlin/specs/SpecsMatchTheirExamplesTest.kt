package com.example.specs

import java.lang.reflect.Method
import java.nio.file.Files
import java.nio.file.Path
import java.util.stream.Collectors
import kotlin.io.path.exists
import kotlin.io.path.isDirectory
import kotlin.io.path.listDirectoryEntries
import kotlin.io.path.name
import kotlin.io.path.readText
import kotlin.io.path.relativeTo
import kotlin.test.assertTrue
import org.junit.jupiter.api.Test

/**
 * The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
 * one scenario, every scenario proves an example that exists, in the spec of its own feature package, and no feature
 * has scenarios while its spec still has open questions. It also holds the layout: every test in the specs module
 * carries [Example], and every scenario sits in a feature package.
 *
 * A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..."
 * and open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A feature is a package
 * directly below the package of [Example]: the package `ordercancellation` (or `order_cancellation`) belongs to
 * order-cancellation.md. Scenarios are found by reflection over the compiled classes of this module (the folder that
 * holds [Example]).
 *
 * Copy this file next to [Example] in the specs module; set [SPEC_FOLDER].
 */
class SpecsMatchTheirExamplesTest {

    companion object {
        /** The spec folder, from the repository root. */
        const val SPEC_FOLDER = "docs/specs"

        private val EXAMPLE_ID = Regex("""^### Example (?<id>[A-Z][A-Z0-9]*-\d+):""", RegexOption.MULTILINE)
        private val OPEN_QUESTION = Regex("""^- \[ \] (?<q>.+)$""", RegexOption.MULTILINE)
        private val STATUS = Regex("""^Status:\s*(?<s>\w+)""", RegexOption.MULTILINE)
        private val TEST_ANNOTATIONS = setOf("Test", "ParameterizedTest", "RepeatedTest", "TestFactory", "TestTemplate")
    }

    private data class Spec(val name: String, val status: String, val examples: List<String>, val open: List<String>)

    private data class Scenario(val id: String, val name: String, val feature: String)

    @Test
    fun `every agreed example has one scenario and every scenario an example`() {
        val specs = readSpecs()
        val problems = mutableListOf<String>()
        val scenarios = scenarios(problems)

        for ((id, group) in scenarios.groupBy { it.id }.toSortedMap()) {
            if (group.size > 1) {
                val names = group.joinToString(", ") { it.name }
                problems += "$id is proved by ${group.size} scenarios ($names): one example, one scenario"
            }
            val home = specs.firstOrNull { id in it.examples }
            for (s in group) {
                problems += when {
                    home == null -> "${s.name} proves $id, which no spec in $SPEC_FOLDER holds"
                    !same(home.name, s.feature) ->
                        "${s.name} proves $id from ${home.name}.md, but sits in the feature package ${s.feature}"
                    else -> continue
                }
            }
        }

        for (spec in specs) {
            val built = scenarios.any { same(spec.name, it.feature) }
            if (spec.open.isNotEmpty() && (spec.status == "Agreed" || built)) {
                problems += "${spec.name}.md has open questions (${spec.open.joinToString("; ")}): " +
                    "answer them before it is agreed or built"
            }
            if (spec.status == "Agreed") {
                spec.examples.filter { id -> scenarios.none { it.id == id } }
                    .forEach { problems += "$it in ${spec.name}.md has no scenario" }
            }
        }

        assertTrue(problems.isEmpty(), "Specs and scenarios disagree:\n" + problems.joinToString("\n"))
    }

    private fun same(specName: String, featurePackage: String) =
        specName.replace(Regex("[-_]"), "").equals(featurePackage.replace(Regex("[-_]"), ""), ignoreCase = true)

    private fun readSpecs(): List<Spec> {
        val folder = repositoryRoot().resolve(SPEC_FOLDER)
        if (!folder.isDirectory()) return emptyList()
        return folder.listDirectoryEntries("*.md").sortedBy { it.name }.map { f ->
            val text = f.readText()
            val questions = text.indexOf("## Open questions")
            val open = if (questions < 0) {
                emptyList()
            } else {
                OPEN_QUESTION.findAll(text.substring(questions)).map { it.groups["q"]!!.value.trim() }.toList()
            }
            val status = STATUS.find(text)?.groups?.get("s")?.value ?: "Agreed"
            val examples = EXAMPLE_ID.findAll(text).map { it.groups["id"]!!.value }.toList()
            Spec(f.name.removeSuffix(".md"), status, examples, open)
        }
    }

    /** The scenarios of this module, by reflection; a test without an id or outside a feature package is a problem. */
    private fun scenarios(problems: MutableList<String>): List<Scenario> {
        val root = packageOf(Example::class.java)
        val classes = Path.of(Example::class.java.protectionDomain.codeSource.location.toURI())
        val names = Files.walk(classes).use { walk ->
            walk.filter { it.toString().endsWith(".class") }
                .map { it.relativeTo(classes).toString().replace('\\', '/').removeSuffix(".class").replace('/', '.') }
                .filter { !it.endsWith("module-info") && !it.endsWith("package-info") }
                .sorted().collect(Collectors.toList())
        }
        val scenarios = mutableListOf<Scenario>()
        val types = names.map { Class.forName(it, false, Example::class.java.classLoader) }
            .filter { it != SpecsMatchTheirExamplesTest::class.java && !it.isSynthetic }
        for (type in types) {
            val pkg = packageOf(type)
            val feature = if (pkg.startsWith("$root.")) pkg.removePrefix("$root.").substringBefore('.') else ""
            for (method in type.declaredMethods.filter { !it.isSynthetic }) {
                val example = method.getAnnotation(Example::class.java)
                val scenario = "${type.simpleName}.${method.name}"
                when {
                    example == null && isTest(method) -> problems += "$scenario is a scenario without an example id: " +
                        "add @Example(\"<id>\") naming the example it proves"
                    example == null -> Unit
                    feature.isEmpty() -> problems +=
                        "$scenario sits outside a feature package: move it into the package of its feature, below $root"
                    else -> scenarios += Scenario(example.value, scenario, feature)
                }
            }
        }
        return scenarios
    }

    private fun isTest(method: Method) = method.annotations.map { it.annotationClass.java }
        .any { packageOf(it).startsWith("org.junit") && it.simpleName in TEST_ANNOTATIONS }

    private fun packageOf(type: Class<*>) = type.name.substringBeforeLast('.', "")

    private fun repositoryRoot(): Path =
        System.getenv("SPEC_REPOSITORY_ROOT")?.takeIf { it.isNotEmpty() }?.let { Path.of(it) }
            ?: generateSequence(Path.of("").toAbsolutePath()) { it.parent }.firstOrNull { it.resolve(".git").exists() }
            ?: error("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT")
}
