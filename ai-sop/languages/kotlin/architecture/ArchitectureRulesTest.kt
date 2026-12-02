package com.example.architecture

import com.tngtech.archunit.ArchConfiguration
import com.tngtech.archunit.core.domain.JavaClasses
import com.tngtech.archunit.core.importer.ClassFileImporter
import com.tngtech.archunit.core.importer.ImportOption
import com.tngtech.archunit.lang.ArchRule
import com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses
import com.tngtech.archunit.library.freeze.FreezingArchRule
import java.nio.file.Path
import java.util.Properties
import java.util.regex.Pattern
import kotlin.io.path.exists
import kotlin.io.path.readLines
import kotlin.io.path.reader
import kotlin.test.fail
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.TestFactory

/**
 * The architecture decisions this code keeps, as ArchUnit rules over the compiled Kotlin (and Java) classes. Each rule
 * ends in `.because("ADR-nnnn why")`: the failure message then names the decision. Today's breaches are frozen:
 * ArchUnit keeps them, one line per breach, in the store folder set in `archunit.properties` (default
 * `architecture-exceptions`), and fails on any breach not in it. With `freeze.store.default.allowStoreUpdate=false` a
 * frozen breach that no longer occurs fails too, so the list can only shrink. A rule without an ADR, and a store left
 * from a removed or reworded rule, fail as well.
 *
 * Copy this file and `archunit.properties` (into `src/test/resources`, or `src/jvmTest/resources` in a multiplatform
 * module) into the test source set that has every module of the system on its classpath; set the package line,
 * [ROOT_PACKAGE] and [RULES]. Freeze today's breaches once with both
 * `-Darchunit.freeze.store.default.allowStoreCreation=true -Darchunit.freeze.store.default.allowStoreUpdate=true`
 * (ArchUnit writes a new store as an update) and commit the store folder.
 */
class ArchitectureRulesTest {

    companion object {
        /** The system's own code: every class under this package on this test's classpath, tests excluded. */
        const val ROOT_PACKAGE = "com.example"

        /** One rule per decision; each names its ADR in because(...). */
        val RULES: List<ArchRule> = listOf(
            noClasses().that().resideInAPackage("..domain..")
                .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
                .because("ADR-0002 the domain depends on nothing outward"),
            noClasses().that().resideInAPackage("..web..")
                .should().dependOnClassesThat().resideInAPackage("java.sql..")
                .because("ADR-0004 the web layer reaches the database only through a repository"),
        )

        /** Test classes of a Kotlin JVM module (build/classes/kotlin/test), and of a multiplatform one (jvm/test). */
        private val MULTIPLATFORM_TESTS = Pattern.compile(".*/build/classes/kotlin/[^/]+/test/.*")
        private val NOT_TESTS = ImportOption { location ->
            ImportOption.Predefined.DO_NOT_INCLUDE_TESTS.includes(location) && !location.matches(MULTIPLATFORM_TESTS)
        }

        val CLASSES: JavaClasses by lazy {
            ClassFileImporter().withImportOption(NOT_TESTS).importPackages(ROOT_PACKAGE)
        }

        private val ADR = Regex("""because (ADR-\d+[^\n]*)""")
        private const val STORE_CREATION = "-Darchunit.freeze.store.default.allowStoreCreation=true"
        private const val STORE_UPDATE = "-Darchunit.freeze.store.default.allowStoreUpdate=true"
    }

    @TestFactory
    fun `every decision holds beyond its frozen breaches`(): List<DynamicTest> =
        RULES.map { rule -> DynamicTest.dynamicTest(decision(rule)) { holds(rule) } }

    @Test
    fun `every frozen store belongs to a rule`() {
        val storedRules = store().resolve("stored.rules")
        if (!storedRules.exists()) return
        val descriptions = RULES.map { it.description }.toSet()
        val orphans = read(storedRules).stringPropertyNames().filter { it !in descriptions }.sorted()
        if (orphans.isNotEmpty()) {
            fail(
                "Frozen breaches for a rule that is no longer in RULES (its text changed or it was removed); " +
                    "delete its line from $storedRules and its file, then freeze again only if the rule is new:\n" +
                    orphans.joinToString("\n"),
            )
        }
    }

    private fun holds(rule: ArchRule) {
        if (ADR.find(rule.description) == null) {
            fail("'${rule.description}' names no ADR: end it with .because(\"ADR-nnnn why\")")
        }
        try {
            FreezingArchRule.freeze(rule).check(CLASSES)
        } catch (e: RuntimeException) {
            // ArchUnit's store exceptions are not public. With creation and updates off they mean: there is no store
            // yet, the rule has none, or a frozen breach is gone.
            val kind = e.javaClass.simpleName
            if (kind != "StoreUpdateFailedException" && kind != "StoreInitializationFailedException") throw e
            if (frozenFile(rule) == null) {
                fail(
                    "${decision(rule)}: this rule has no frozen store (a new or reworded rule). Freeze today's " +
                        "breaches once with $STORE_CREATION $STORE_UPDATE, read the new lines, commit ${store()}",
                )
            }
            fail(
                "${decision(rule)}: a frozen breach no longer occurs, so the exceptions must shrink. Delete these " +
                    "lines from its file in ${store()} (or run once with $STORE_UPDATE and commit the result):\n" +
                    stale(rule).joinToString("\n"),
            )
        }
    }

    /** The frozen lines of a rule that match no breach today (line numbers ignored, as ArchUnit's own matcher does). */
    private fun stale(rule: ArchRule): List<String> {
        val file = frozenFile(rule) ?: return emptyList()
        val now = rule.evaluate(CLASSES).failureReport.details.map(::withoutNumbers).toSet()
        return store().resolve(file).readLines().filter { it.isNotBlank() && withoutNumbers(it) !in now }
    }

    /** The store file that holds a rule's frozen breaches, or null when the rule has none. */
    private fun frozenFile(rule: ArchRule): String? {
        val storedRules = store().resolve("stored.rules")
        return if (storedRules.exists()) read(storedRules).getProperty(rule.description) else null
    }

    private fun withoutNumbers(line: String) =
        line.replace(Regex(""":\d+\)"""), ")").replace(Regex("""\$\d+"""), "\\$")

    private fun decision(rule: ArchRule) = ADR.find(rule.description)?.groupValues?.get(1) ?: rule.description

    private fun store(): Path =
        Path.of(ArchConfiguration.get().getPropertyOrDefault("freeze.store.default.path", "archunit_store"))

    private fun read(file: Path) = Properties().apply { file.reader().use { load(it) } }
}
