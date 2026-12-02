package com.example.architecture;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static org.junit.jupiter.api.Assertions.fail;

import com.tngtech.archunit.ArchConfiguration;
import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.lang.ArchRule;
import com.tngtech.archunit.library.freeze.FreezingArchRule;
import java.io.IOException;
import java.io.Reader;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestFactory;

/**
 * The architecture decisions this code keeps, as ArchUnit rules. Each rule ends in {@code .because("ADR-nnnn why")}: the
 * failure message then names the decision. Today's breaches are frozen: ArchUnit keeps them, one line per breach, in the
 * store folder set in {@code archunit.properties} (default {@code architecture-exceptions}), and fails on any breach not in
 * it. With {@code freeze.store.default.allowStoreUpdate=false} a frozen breach that no longer occurs fails too, so the list
 * can only shrink.
 *
 * <p>Copy this file and {@code archunit.properties} (into {@code src/test/resources}) into the test project that has every
 * module of the system on its classpath; set the package line, {@link #ROOT_PACKAGE} and {@link #RULES}. Freeze today's
 * breaches once with {@code -Darchunit.freeze.store.default.allowStoreCreation=true
 * -Darchunit.freeze.store.default.allowStoreUpdate=true} (both: ArchUnit writes a new store as an update) and commit the
 * store folder.
 */
class ArchitectureRulesTest {

    /** The system's own code: every class under this package on this test project's classpath, tests excluded. */
    static final String ROOT_PACKAGE = "com.example";

    /** One rule per decision; each names its ADR in because(...). */
    static final List<ArchRule> RULES = List.of(
            noClasses().that().resideInAPackage("..domain..")
                    .should().dependOnClassesThat().resideInAPackage("..infrastructure..")
                    .because("ADR-0002 the domain depends on nothing outward"),
            noClasses().that().resideInAPackage("..web..")
                    .should().dependOnClassesThat().resideInAPackage("java.sql..")
                    .because("ADR-0004 the web layer reaches the database only through a repository"));

    static final JavaClasses CLASSES = new ClassFileImporter()
            .withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS)
            .importPackages(ROOT_PACKAGE);

    static final Pattern ADR = Pattern.compile("because (ADR-\\d+[^\\n]*)");

    @TestFactory
    Stream<DynamicTest> every_decision_holds_beyond_its_frozen_breaches() {
        return RULES.stream().map(rule -> DynamicTest.dynamicTest(decision(rule), () -> holds(rule)));
    }

    @Test
    void every_frozen_store_belongs_to_a_rule() throws IOException {
        Path storedRules = store().resolve("stored.rules");
        if (!Files.exists(storedRules)) return;
        Set<String> descriptions = RULES.stream().map(ArchRule::getDescription).collect(Collectors.toSet());
        List<String> orphans = new ArrayList<>();
        for (String frozen : read(storedRules).stringPropertyNames())
            if (!descriptions.contains(frozen)) orphans.add(frozen);
        if (!orphans.isEmpty())
            fail("Frozen breaches for a rule that is no longer in RULES (its text changed or it was removed); delete its line"
                    + " from " + storedRules + " and its file, then freeze again only if the rule is new:\n"
                    + String.join("\n", orphans));
    }

    static void holds(ArchRule rule) throws IOException {
        if (!ADR.matcher(rule.getDescription()).find())
            fail("'" + rule.getDescription() + "' names no ADR: end it with .because(\"ADR-nnnn why\")");
        try {
            FreezingArchRule.freeze(rule).check(CLASSES);
        } catch (RuntimeException e) {
            // ArchUnit's store exceptions are not public. With creation and updates off they mean: there is no store yet,
            // the rule has none, or a frozen breach is gone.
            String kind = e.getClass().getSimpleName();
            if (!kind.equals("StoreUpdateFailedException") && !kind.equals("StoreInitializationFailedException")) throw e;
            if (frozenFile(rule) == null)
                fail(decision(rule) + ": this rule has no frozen store (a new or reworded rule). Freeze today's breaches once"
                        + " with -Darchunit.freeze.store.default.allowStoreCreation=true"
                        + " -Darchunit.freeze.store.default.allowStoreUpdate=true, read the new lines, commit " + store());
            fail(decision(rule) + ": a frozen breach no longer occurs, so the exceptions must shrink. Delete these lines from"
                    + " its file in " + store() + " (or run once with -Darchunit.freeze.store.default.allowStoreUpdate=true"
                    + " and commit the result):\n" + String.join("\n", stale(rule)));
        }
    }

    /** The frozen lines of a rule that match no breach today (line numbers ignored, as ArchUnit's own matcher does). */
    static List<String> stale(ArchRule rule) throws IOException {
        String file = frozenFile(rule);
        if (file == null) return List.of();
        Set<String> now = rule.evaluate(CLASSES).getFailureReport().getDetails().stream()
                .map(ArchitectureRulesTest::withoutNumbers).collect(Collectors.toSet());
        return Files.readAllLines(store().resolve(file)).stream()
                .filter(line -> !line.isBlank() && !now.contains(withoutNumbers(line))).toList();
    }

    /** The store file that holds a rule's frozen breaches, or null when the rule has none. */
    static String frozenFile(ArchRule rule) throws IOException {
        Path storedRules = store().resolve("stored.rules");
        return Files.exists(storedRules) ? read(storedRules).getProperty(rule.getDescription()) : null;
    }

    static String withoutNumbers(String line) {
        return line.replaceAll(":\\d+\\)", ")").replaceAll("\\$\\d+", "\\$");
    }

    static String decision(ArchRule rule) {
        Matcher m = ADR.matcher(rule.getDescription());
        return m.find() ? m.group(1) : rule.getDescription();
    }

    static Path store() {
        return Path.of(ArchConfiguration.get().getPropertyOrDefault("freeze.store.default.path", "archunit_store"));
    }

    static Properties read(Path file) throws IOException {
        Properties properties = new Properties();
        try (Reader reader = Files.newBufferedReader(file)) {
            properties.load(reader);
        }
        return properties;
    }
}
