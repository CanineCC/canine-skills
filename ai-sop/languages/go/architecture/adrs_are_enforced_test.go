// Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in adrFolder and
// its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
// heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an ADR
// whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted
// ADR kept in its own format, under "## <its file name>" in the register adrFolder/enforced-by.md, of the form
// "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a path does not exist ("path:line" and
// "path#Name" are read as "path"), or a review-only line gives no reason. Proposed and superseded decisions are not
// checked; README.md, template* and the register are not decisions.
//
// Copy this file into a test folder of the module (architecture/ next to go.mod) and set adrFolder. The root is
// ADR_REPOSITORY_ROOT when set, else the nearest folder above the test holding .git.
package architecture

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"testing"
)

const (
	// adrFolder is the ADR folder, from the repository root.
	adrFolder = "docs/adr"
	// adrRegister holds the enforcement of adopted ADRs whose text stays as it was: "## <file name>" then its lines.
	adrRegister = "enforced-by.md"
)

var (
	adrKinds     = []string{"compile", "analyzer", "architecture-test", "behaviour-test", "review-only"}
	adrLine      = regexp.MustCompile("^- `([a-z-]+)`:\\s*(.*)$")
	adrFirstPath = regexp.MustCompile("^`([^`]+)`")
	adrPathTail  = regexp.MustCompile(`[:#].*$`)
	adrStatus    = []*regexp.Regexp{
		regexp.MustCompile(`(?mi)^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}([A-Za-z]+)`),       // Status: X, **Status:** X, **Status**: X
		regexp.MustCompile(`(?mi)^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}([A-Za-z]+)`),        // ## Status, then the value on its own line
		regexp.MustCompile(`(?msi)\A---\s*$.*?^status:\s*"?([A-Za-z]+)`),                // front matter
		regexp.MustCompile(`(?mi)^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}([A-Za-z]+)`), // a table row: | **Status** | Accepted |
	}
)

func TestEveryAcceptedDecisionNamesAnEnforcementThatExists(t *testing.T) {
	root := adrRepositoryRoot(t)
	folder := filepath.Join(root, adrFolder)
	if info, err := os.Stat(folder); err != nil || !info.IsDir() {
		t.Fatalf("no ADR folder at %s: set adrFolder at the top of this test", adrFolder)
	}
	register, _ := os.ReadFile(filepath.Join(folder, adrRegister))
	files, _ := filepath.Glob(filepath.Join(folder, "*.md"))
	sort.Strings(files)

	var problems []string
	for _, adr := range files {
		name := filepath.Base(adr)
		lower := strings.ToLower(name)
		if name == adrRegister || lower == "readme.md" || strings.HasPrefix(lower, "template") {
			continue
		}
		text, err := os.ReadFile(adr)
		if err != nil {
			t.Fatal(err)
		}
		status, ok := statusOf(string(text))
		if !ok {
			problems = append(problems, fmt.Sprintf("%s: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)", name))
			continue
		}
		if !strings.HasPrefix(status, "accepted") {
			continue
		}
		lines := section(string(text), "Enforced by")
		if len(lines) == 0 {
			lines = section(string(register), name)
		}
		if len(lines) == 0 {
			problems = append(problems, fmt.Sprintf("%s: accepted, but no line under '## Enforced by'", name))
			continue
		}
		for _, line := range lines {
			m := adrLine.FindStringSubmatch(line)
			if m == nil {
				problems = append(problems, fmt.Sprintf("%s: '%s' is not '- `kind`: `path` ...'", name, line))
				continue
			}
			kind, rest := m[1], strings.TrimSpace(m[2])
			if !slices.Contains(adrKinds, kind) {
				problems = append(problems, fmt.Sprintf("%s: unknown kind '%s' (one of %s)", name, kind, strings.Join(adrKinds, ", ")))
				continue
			}
			if kind == "review-only" {
				if len(rest) < 20 || strings.Contains(strings.ToLower(rest), "not yet enforced") {
					problems = append(problems, fmt.Sprintf("%s: review-only needs the reason no check can decide it and what a reviewer looks for", name))
				}
				continue
			}
			path := adrFirstPath.FindStringSubmatch(rest)
			if path == nil {
				problems = append(problems, fmt.Sprintf("%s: '%s' names no file or setting in backticks", name, kind))
				continue
			}
			file := adrPathTail.ReplaceAllString(path[1], "")
			if _, err := os.Stat(filepath.Join(root, file)); err != nil {
				problems = append(problems, fmt.Sprintf("%s: '%s' names %s, which does not exist", name, kind, file))
			}
		}
	}
	if len(problems) > 0 {
		t.Errorf("Decisions without a working enforcement:\n%s", strings.Join(problems, "\n"))
	}
}

// section returns the "- " lines under the level-2 heading "## <heading>", up to the next level-2 heading.
func section(text, heading string) []string {
	var out []string
	inside := false
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimRight(line, " \t\r")
		if strings.HasPrefix(line, "## ") {
			inside = strings.TrimSpace(line[3:]) == heading
			continue
		}
		if inside && strings.HasPrefix(line, "- ") {
			out = append(out, line)
		}
	}
	return out
}

// statusOf returns the status in any common form, lower-cased, and false when none can be read.
func statusOf(text string) (string, bool) {
	for _, form := range adrStatus {
		if m := form.FindStringSubmatch(text); m != nil {
			return strings.ToLower(m[1]), true
		}
	}
	return "", false
}

func adrRepositoryRoot(t *testing.T) string {
	if root := os.Getenv("ADR_REPOSITORY_ROOT"); root != "" {
		return root
	}
	dir, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	for ; ; dir = filepath.Dir(dir) {
		if _, err := os.Stat(filepath.Join(dir, ".git")); err == nil {
			return dir
		}
		if dir == filepath.Dir(dir) {
			t.Fatal("no repository root above the test's folder; set ADR_REPOSITORY_ROOT")
		}
	}
}
