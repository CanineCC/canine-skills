package com.example.specs;

import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.lang.annotation.Annotation;
import java.lang.reflect.Method;
import java.net.URISyntaxException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;

/**
 * The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly one
 * scenario, every scenario proves an example that exists, in the spec of its own feature package, and no feature has
 * scenarios while its spec still has open questions. It also holds the layout: every test in the specs module carries
 * {@code @Example}, and every scenario sits in a feature package.
 *
 * <p>A spec is docs/specs/&lt;feature&gt;.md with "Status: Draft" or "Status: Agreed", examples as
 * "### Example ORD-1: ..." and open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions".
 * A feature is a package directly below the package of {@link Example}: the package {@code ordercancellation} (or
 * {@code order_cancellation}) belongs to order-cancellation.md. Scenarios are found by reflection over the compiled
 * classes of this module (the folder or jar that holds {@link Example}).
 *
 * <p>Copy this file next to {@link Example} in the specs module; set {@link #SPEC_FOLDER}.
 */
class SpecsMatchTheirExamplesTest {

    /** The spec folder, from the repository root. */
    static final String SPEC_FOLDER = "docs/specs";

    static final Pattern EXAMPLE_ID = Pattern.compile("^### Example (?<id>[A-Z][A-Z0-9]*-\\d+):", Pattern.MULTILINE);
    static final Pattern OPEN_QUESTION = Pattern.compile("^- \\[ \\] (?<q>.+)$", Pattern.MULTILINE);
    static final Pattern STATUS = Pattern.compile("^Status:\\s*(?<s>\\w+)", Pattern.MULTILINE);
    static final Set<String> TEST_ANNOTATIONS = Set.of("Test", "ParameterizedTest", "RepeatedTest", "TestFactory", "TestTemplate");

    record Spec(String name, String status, List<String> examples, List<String> openQuestions) {}

    record Scenario(String id, String name, String feature) {}

    @Test
    void every_agreed_example_has_one_scenario_and_every_scenario_an_example() throws Exception {
        List<Spec> specs = readSpecs();
        List<String> problems = new ArrayList<>();
        List<Scenario> scenarios = scenarios(problems);

        Map<String, List<Scenario>> byId = scenarios.stream()
                .collect(Collectors.groupingBy(Scenario::id, java.util.TreeMap::new, Collectors.toList()));
        byId.forEach((id, group) -> {
            if (group.size() > 1)
                problems.add(id + " is proved by " + group.size() + " scenarios ("
                        + group.stream().map(Scenario::name).collect(Collectors.joining(", ")) + "): one example, one scenario");
            for (Scenario s : group) {
                Spec home = specs.stream().filter(spec -> spec.examples().contains(id)).findFirst().orElse(null);
                if (home == null) problems.add(s.name() + " proves " + id + ", which no spec in " + SPEC_FOLDER + " holds");
                else if (!same(home.name(), s.feature()))
                    problems.add(s.name() + " proves " + id + " from " + home.name() + ".md, but sits in the feature package "
                            + s.feature());
            }
        });

        for (Spec spec : specs) {
            boolean built = scenarios.stream().anyMatch(s -> same(spec.name(), s.feature()));
            if (!spec.openQuestions().isEmpty() && (spec.status().equals("Agreed") || built))
                problems.add(spec.name() + ".md has open questions (" + String.join("; ", spec.openQuestions())
                        + "): answer them before it is agreed or built");
            if (!spec.status().equals("Agreed")) continue;
            for (String id : spec.examples())
                if (scenarios.stream().noneMatch(s -> s.id().equals(id)))
                    problems.add(id + " in " + spec.name() + ".md has no scenario");
        }

        assertTrue(problems.isEmpty(), "Specs and scenarios disagree:\n" + String.join("\n", problems));
    }

    static boolean same(String specName, String featurePackage) {
        return specName.replaceAll("[-_]", "").equalsIgnoreCase(featurePackage.replaceAll("[-_]", ""));
    }

    static List<Spec> readSpecs() throws IOException {
        Path folder = repositoryRoot().resolve(SPEC_FOLDER);
        if (!Files.isDirectory(folder)) return List.of();
        List<Path> files;
        try (Stream<Path> list = Files.list(folder)) {
            files = list.filter(f -> f.toString().endsWith(".md")).sorted().toList();
        }
        List<Spec> specs = new ArrayList<>();
        for (Path f : files) {
            String text = Files.readString(f);
            List<String> open = new ArrayList<>();
            int questions = text.indexOf("## Open questions");
            if (questions >= 0) {
                Matcher q = OPEN_QUESTION.matcher(text.substring(questions));
                while (q.find()) open.add(q.group("q").trim());
            }
            Matcher status = STATUS.matcher(text);
            List<String> examples = new ArrayList<>();
            Matcher e = EXAMPLE_ID.matcher(text);
            while (e.find()) examples.add(e.group("id"));
            String name = f.getFileName().toString().replaceAll("\\.md$", "");
            specs.add(new Spec(name, status.find() ? status.group("s") : "Agreed", examples, open));
        }
        return specs;
    }

    /** The scenarios of this module, by reflection; a test without an id or outside a feature package is a problem. */
    static List<Scenario> scenarios(List<String> problems) throws IOException, URISyntaxException, ClassNotFoundException {
        String root = Example.class.getPackageName();
        Path classes = Path.of(Example.class.getProtectionDomain().getCodeSource().getLocation().toURI());
        List<String> names;
        try (Stream<Path> walk = Files.walk(classes)) {
            names = walk.filter(p -> p.toString().endsWith(".class"))
                    .map(p -> classes.relativize(p).toString().replace('\\', '/').replaceAll("\\.class$", "").replace('/', '.'))
                    .filter(n -> !n.endsWith("module-info") && !n.endsWith("package-info"))
                    .sorted().toList();
        }
        List<Scenario> scenarios = new ArrayList<>();
        for (String name : names) {
            Class<?> type = Class.forName(name, false, Example.class.getClassLoader());
            if (type == SpecsMatchTheirExamplesTest.class) continue;
            String rest = type.getPackageName().startsWith(root + ".") ? type.getPackageName().substring(root.length() + 1) : "";
            String feature = rest.split("\\.")[0];
            for (Method method : type.getDeclaredMethods()) {
                boolean isTest = Stream.of(method.getAnnotations()).map(Annotation::annotationType)
                        .anyMatch(a -> a.getPackageName().startsWith("org.junit") && TEST_ANNOTATIONS.contains(a.getSimpleName()));
                Example example = method.getAnnotation(Example.class);
                String scenario = type.getSimpleName() + "." + method.getName();
                if (isTest && example == null)
                    problems.add(scenario + " is a scenario without an example id: add @Example(\"<id>\") naming the example it proves");
                if (example == null) continue;
                if (feature.isEmpty())
                    problems.add(scenario + " sits outside a feature package: move it into the package of its feature, below " + root);
                else scenarios.add(new Scenario(example.value(), scenario, feature));
            }
        }
        return scenarios;
    }

    static Path repositoryRoot() {
        String fromEnvironment = System.getenv("SPEC_REPOSITORY_ROOT");
        if (fromEnvironment != null && !fromEnvironment.isEmpty()) return Path.of(fromEnvironment);
        for (Path dir = Path.of("").toAbsolutePath(); dir != null; dir = dir.getParent())
            if (Files.exists(dir.resolve(".git"))) return dir;
        throw new IllegalStateException("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT");
    }
}
