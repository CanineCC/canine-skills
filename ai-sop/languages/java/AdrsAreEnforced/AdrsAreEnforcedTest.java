package com.example.architecture;

import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;

/**
 * Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in
 * {@link #ADR_FOLDER} and its status in any common form ("Status: Accepted", "**Status:** Accepted", a "## Status"
 * heading, a table row "| **Status** | Accepted |", or "status:" in front matter); an ADR whose status cannot be read
 * fails. For an accepted one, takes the lines
 * under its "## Enforced by", or, for an adopted ADR kept in its own format, under its file name in the register
 * {@link #REGISTER}, of the form {@code - `kind`: `path` ...}, and fails when there are none, a kind is unknown, a path
 * does not exist, or a {@code review-only} line gives no reason. Proposed and superseded decisions are not checked.
 * Copy this file into the existing test project, set the package line and {@link #ADR_FOLDER}.
 */
class AdrsAreEnforcedTest {

    /** The ADR folder, from the repository root. */
    static final String ADR_FOLDER = "docs/adr";

    /** The register for adopted ADRs whose text stays as it was: "## &lt;file name&gt;" then its lines. */
    static final String REGISTER = "enforced-by.md";

    static final List<String> KINDS = List.of("compile", "analyzer", "architecture-test", "behaviour-test", "review-only");
    static final Pattern LINE = Pattern.compile("^- `(?<kind>[a-z-]+)`:\\s*(?<rest>.*)$");
    static final Pattern FIRST_PATH = Pattern.compile("^`(?<path>[^`]+)`");
    static final List<Pattern> STATUS_FORMS = Stream.of(
                    "^\\*{0,2}Status:?\\*{0,2}:?\\s*\\*{0,2}(?<s>[A-Za-z]+)",      // Status: X, **Status:** X, **Status**: X
                    "^#{2,3}\\s*Status\\s*$\\s*^\\s*\\*{0,2}(?<s>[A-Za-z]+)",    // ## Status, then the value on its own line
                    "^\\|\\s*\\*{0,2}Status\\*{0,2}\\s*\\|\\s*\\*{0,2}(?<s>[A-Za-z]+)",   // | **Status** | X |
                    "\\A---\\s*$.*?^status:\\s*\"?(?<s>[A-Za-z]+)")             // front matter
            .map(f -> Pattern.compile(f, Pattern.MULTILINE | Pattern.DOTALL | Pattern.CASE_INSENSITIVE)).toList();

    @Test
    void every_accepted_decision_names_an_enforcement_that_exists() throws IOException {
        Path root = repositoryRoot();
        Path folder = root.resolve(ADR_FOLDER);
        assertTrue(Files.isDirectory(folder), "no ADR folder at " + ADR_FOLDER + ": set ADR_FOLDER at the top of this test");

        List<String> problems = new ArrayList<>();
        Path registerPath = folder.resolve(REGISTER);
        String register = Files.exists(registerPath) ? Files.readString(registerPath) : "";
        List<Path> adrs;
        try (Stream<Path> files = Files.list(folder)) {
            adrs = files.filter(f -> f.toString().endsWith(".md")).sorted().toList();
        }
        for (Path adr : adrs) {
            String name = adr.getFileName().toString();
            if (name.equals(REGISTER) || name.equalsIgnoreCase("README.md") || name.toLowerCase().startsWith("template")) continue;
            String text = Files.readString(adr);
            String status = statusOf(text);
            if (status == null) {
                problems.add(name + ": its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)");
                continue;
            }
            if (!status.startsWith("accepted")) continue;

            List<String> lines = section(text, "Enforced by");
            if (lines.isEmpty()) lines = section(register, Pattern.quote(name));
            if (lines.isEmpty()) {
                problems.add(name + ": accepted, but no line under '## Enforced by'");
                continue;
            }
            for (String line : lines) {
                Matcher m = LINE.matcher(line);
                if (!m.matches()) {
                    problems.add(name + ": '" + line + "' is not '- `kind`: `path` ...'");
                    continue;
                }
                String kind = m.group("kind");
                String rest = m.group("rest").trim();
                if (!KINDS.contains(kind)) {
                    problems.add(name + ": unknown kind '" + kind + "' (one of " + String.join(", ", KINDS) + ")");
                    continue;
                }
                if (kind.equals("review-only")) {
                    if (rest.length() < 20 || rest.toLowerCase().contains("not yet enforced"))
                        problems.add(name + ": review-only needs the reason no check can decide it and what a reviewer looks for");
                    continue;
                }
                Matcher path = FIRST_PATH.matcher(rest);
                if (!path.find()) {
                    problems.add(name + ": '" + kind + "' names no file or setting in backticks");
                    continue;
                }
                String file = path.group("path").replaceAll("[:#].*$", "");
                if (!Files.exists(root.resolve(file)))
                    problems.add(name + ": '" + kind + "' names " + file + ", which does not exist");
            }
        }

        assertTrue(problems.isEmpty(), "Decisions without a working enforcement:\n" + String.join("\n", problems));
    }

    /** The "- " lines under the level-2 heading whose text matches {@code heading} (a regex). */
    static List<String> section(String text, String heading) {
        Matcher section = Pattern.compile("^## " + heading + "\\s*$(?<body>.*?)(?=^## |\\z)", Pattern.MULTILINE | Pattern.DOTALL)
                .matcher(text);
        if (!section.find()) return List.of();
        return section.group("body").lines().map(String::stripTrailing).filter(l -> l.startsWith("- ")).toList();
    }

    /** The status in any common form, lower-cased, or null when none can be read. */
    static String statusOf(String text) {
        for (Pattern form : STATUS_FORMS) {
            Matcher m = form.matcher(text);
            if (m.find()) return m.group("s").toLowerCase();
        }
        return null;
    }

    static Path repositoryRoot() {
        String fromEnvironment = System.getenv("ADR_REPOSITORY_ROOT");
        if (fromEnvironment != null && !fromEnvironment.isEmpty()) return Path.of(fromEnvironment);
        for (Path dir = Path.of("").toAbsolutePath(); dir != null; dir = dir.getParent())
            if (Files.exists(dir.resolve(".git"))) return dir;
        throw new IllegalStateException("no repository root above the test's folder; set ADR_REPOSITORY_ROOT");
    }
}
