// The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
// one scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
// scenarios while its spec still has open questions.
//
// A spec is specFolder/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
// open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a test function
// in a feature folder under the folder of this file, with its example id as a line of its doc comment:
//
//	// A paid, unshipped order that is cancelled is refunded in full.
//	//
//	// Example: ORD-1
//	func TestAPaidUnshippedOrderCancelledIsRefundedInFull(t *testing.T) {
//
// The feature folder order-cancellation (or order_cancellation, or OrderCancellation) belongs to order-cancellation.md.
// The layout is checked here too: a test function in this tree without exactly one example id, or one outside a feature
// folder, fails. Only this test is exempt.
//
// Copy this file into the specs folder (specs/ next to go.mod) and set specFolder. The root is SPEC_REPOSITORY_ROOT
// when set, else the nearest folder above the test holding .git.
package specs

import (
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"
	"unicode"
)

// specFolder is the spec folder, from the repository root.
const specFolder = "docs/specs"

var (
	specExampleID    = regexp.MustCompile(`(?m)^### Example ([A-Z][A-Z0-9]*-\d+):`)
	specOpenQuestion = regexp.MustCompile(`(?m)^- \[ \] (.+)$`)
	specStatus       = regexp.MustCompile(`(?m)^Status:\s*(\w+)`)
	scenarioID       = regexp.MustCompile(`^Example:\s*([A-Z][A-Z0-9]*-\d+)\s*$`)
	looksLikeID      = regexp.MustCompile(`(?i)^e?x[a-z]*\s*:?\s*[a-z][a-z0-9]*[-_]?\d+\s*$`)
)

type spec struct {
	name, status            string
	examples, openQuestions []string
}

type scenario struct {
	id, name, feature string
}

func TestSpecsMatchTheirExamples(t *testing.T) {
	specs := readSpecs(t)
	scenarios, problems := readScenarios(t)

	byID := map[string][]scenario{}
	var ids []string
	for _, s := range scenarios {
		if _, seen := byID[s.id]; !seen {
			ids = append(ids, s.id)
		}
		byID[s.id] = append(byID[s.id], s)
	}
	sort.Strings(ids)
	for _, id := range ids {
		group := byID[id]
		if len(group) > 1 {
			var names []string
			for _, s := range group {
				names = append(names, s.name)
			}
			problems = append(problems, fmt.Sprintf("%s is proved by %d scenarios (%s): one example, one scenario", id, len(group), strings.Join(names, ", ")))
		}
		for _, s := range group {
			home := ""
			for _, sp := range specs {
				if contains(sp.examples, id) {
					home = sp.name
					break
				}
			}
			switch {
			case home == "":
				problems = append(problems, fmt.Sprintf("%s proves %s, which no spec in %s holds", s.name, id, specFolder))
			case home != s.feature:
				problems = append(problems, fmt.Sprintf("%s proves %s from %s.md, but sits in the feature folder for %s.md", s.name, id, home, s.feature))
			}
		}
	}

	for _, sp := range specs {
		built := 0
		for _, s := range scenarios {
			if s.feature == sp.name {
				built++
			}
		}
		if len(sp.openQuestions) > 0 && (sp.status == "Agreed" || built > 0) {
			problems = append(problems, fmt.Sprintf("%s.md has open questions (%s): answer them before it is agreed or built", sp.name, strings.Join(sp.openQuestions, "; ")))
		}
		if sp.status != "Agreed" {
			continue
		}
		for _, id := range sp.examples {
			if len(byID[id]) == 0 {
				problems = append(problems, fmt.Sprintf("%s in %s.md has no scenario", id, sp.name))
			}
		}
	}

	if len(problems) > 0 {
		t.Errorf("Specs and scenarios disagree:\n%s", strings.Join(problems, "\n"))
	}
}

func readSpecs(t *testing.T) []spec {
	files, _ := filepath.Glob(filepath.Join(specRepositoryRoot(t), specFolder, "*.md"))
	sort.Strings(files)
	var specs []spec
	for _, f := range files {
		raw, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		text := string(raw)
		sp := spec{name: strings.TrimSuffix(filepath.Base(f), ".md"), status: "Agreed"}
		if m := specStatus.FindStringSubmatch(text); m != nil {
			sp.status = m[1]
		}
		for _, m := range specExampleID.FindAllStringSubmatch(text, -1) {
			sp.examples = append(sp.examples, m[1])
		}
		if i := strings.Index(text, "## Open questions"); i >= 0 {
			for _, m := range specOpenQuestion.FindAllStringSubmatch(text[i:], -1) {
				sp.openQuestions = append(sp.openQuestions, strings.TrimSpace(m[1]))
			}
		}
		specs = append(specs, sp)
	}
	return specs
}

// readScenarios parses every _test.go file under this test's folder (go test runs in it) and returns each test function
// with its example id, and the layout breaches.
func readScenarios(t *testing.T) ([]scenario, []string) {
	here, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	var scenarios []scenario
	var problems []string
	err = filepath.WalkDir(here, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			name := d.Name()
			if path != here && (name == "vendor" || name == "testdata" || strings.HasPrefix(name, ".") || strings.HasPrefix(name, "_")) {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, "_test.go") {
			return nil
		}
		rel, _ := filepath.Rel(here, path)
		rel = filepath.ToSlash(rel)
		file, err := parser.ParseFile(token.NewFileSet(), path, nil, parser.ParseComments)
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s cannot be read as Go: %v", rel, err))
			return nil
		}
		folder := ""
		if i := strings.Index(rel, "/"); i >= 0 {
			folder = rel[:i]
		}
		for _, decl := range file.Decls {
			fn, ok := decl.(*ast.FuncDecl)
			if !ok || !isTest(fn) {
				continue
			}
			name := rel + ":" + fn.Name.Name
			if folder == "" && fn.Name.Name == "TestSpecsMatchTheirExamples" {
				continue
			}
			found, unreadable := exampleIDs(fn)
			for _, line := range unreadable {
				problems = append(problems, fmt.Sprintf("%s has '%s' in its doc comment, which is not 'Example: <ID>' (an id like ORD-1)", name, line))
			}
			switch {
			case folder == "":
				problems = append(problems, fmt.Sprintf("%s is a scenario outside a feature folder: move it into the folder of its spec", name))
			case len(found) == 0:
				problems = append(problems, fmt.Sprintf("%s carries no example id: write '// Example: <ID>' as a line of its doc comment", name))
			case len(found) > 1:
				problems = append(problems, fmt.Sprintf("%s carries %d example ids (%s): one scenario proves one example", name, len(found), strings.Join(found, ", ")))
			}
			if folder != "" {
				for _, id := range found {
					scenarios = append(scenarios, scenario{id: id, name: name, feature: kebab(folder)})
				}
			}
		}
		return nil
	})
	if err != nil {
		t.Fatalf("cannot walk %s: %v", here, err)
	}
	return scenarios, problems
}

// isTest reports whether fn is a test the go tool runs: func TestXxx(t *testing.T), Xxx not starting lower-case.
func isTest(fn *ast.FuncDecl) bool {
	name := fn.Name.Name
	if fn.Recv != nil || !strings.HasPrefix(name, "Test") || name == "TestMain" {
		return false
	}
	if rest := []rune(name[4:]); len(rest) > 0 && unicode.IsLower(rest[0]) {
		return false
	}
	params := fn.Type.Params.List
	if len(params) != 1 {
		return false
	}
	star, ok := params[0].Type.(*ast.StarExpr)
	if !ok {
		return false
	}
	sel, ok := star.X.(*ast.SelectorExpr)
	return ok && sel.Sel.Name == "T"
}

// exampleIDs returns the ids on "Example: <ID>" lines of fn's doc comment, and the lines that start like one but do not
// read as one (a misspelt "Exmaple:", a lower-case id), so those are reported rather than ignored.
func exampleIDs(fn *ast.FuncDecl) (ids, unreadable []string) {
	if fn.Doc == nil {
		return nil, nil
	}
	for _, line := range strings.Split(fn.Doc.Text(), "\n") {
		line = strings.TrimSpace(line)
		if m := scenarioID.FindStringSubmatch(line); m != nil {
			ids = append(ids, m[1])
		} else if looksLikeID.MatchString(line) {
			unreadable = append(unreadable, line)
		}
	}
	return ids, unreadable
}

// kebab turns a folder name into its spec's name: OrderCancellation, order_cancellation and order-cancellation all
// become order-cancellation; PayInAWeek becomes pay-in-a-week and ImportCSVFile import-csv-file.
func kebab(folder string) string {
	var b strings.Builder
	runes := []rune(folder)
	for i, r := range runes {
		if unicode.IsUpper(r) && i > 0 && (unicode.IsLower(runes[i-1]) || unicode.IsDigit(runes[i-1]) ||
			(unicode.IsUpper(runes[i-1]) && i+1 < len(runes) && unicode.IsLower(runes[i+1]))) {
			b.WriteRune('-')
		}
		if r == '_' {
			r = '-'
		}
		b.WriteRune(unicode.ToLower(r))
	}
	return b.String()
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

func specRepositoryRoot(t *testing.T) string {
	if root := os.Getenv("SPEC_REPOSITORY_ROOT"); root != "" {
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
			t.Fatal("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT")
		}
	}
}
