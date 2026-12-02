// The architecture decisions as a test: "files under path P (or in package P) must not use X". The decisions are lines
// in architecture-rules.txt at the repository root, each naming its ADR after '#':
//
//	forbid path:internal/domain/ -> database/sql                       # ADR-0004 the domain knows nothing of storage
//	forbid pkg:example.com/shop/internal/domain -> example.com/shop/internal/store  # ADR-0002 the domain depends on nothing outward
//
// path: matches files by their path from the repository root; pkg: by the import path of the package the file belongs
// to (from the module line of its nearest go.mod), that package and every package under it. The right-hand side is an
// import path: the package itself and every package under it. In Go a package is used only through an import (an unused
// import does not compile), so a use is an import declaration, blank (_) and dot (.) imports included. Test files count;
// generated files (a "// Code generated ... DO NOT EDIT." line) do not.
//
// A breach is reported with its file and line:
//
//	ARCH001 internal/domain/order.go:7 must not use database/sql (ADR-0004 ...; rule 'forbid path:internal/domain/ -> database/sql')
//
// Today's known breaches are lines in architecture-exceptions.txt, one per file and imported package
// (internal/domain/order.go -> database/sql). An exception covers that import in that file only: another package
// imported by that file, or the same package in another file, still fails. An exception that matches nothing any more
// is ARCH002, so the list can only shrink. A line that cannot be read, or a rule that names no ADR, is ARCH003.
//
// Copy this file into a folder of the module at the repository root (architecture/ next to go.mod); it uses the
// standard library only and runs with the other tests (go test ./...). The root is ARCHITECTURE_REPOSITORY_ROOT when
// set, else the nearest folder above the test holding .git. Folders named vendor or testdata, and those starting with
// '.' or '_', are skipped, as the go tool skips them.
package architecture

import (
	"bufio"
	"fmt"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"testing"
)

const (
	rulesFile      = "architecture-rules.txt"
	exceptionsFile = "architecture-exceptions.txt"
)

var (
	ruleLine      = regexp.MustCompile(`^forbid\s+(path|pkg):(\S+)\s*->\s*(\S+)\s*(?:#\s*(.*\S))?\s*$`)
	exceptionLine = regexp.MustCompile(`^(\S+)\s*->\s*(\S+)\s*(?:#.*)?$`)
	generated     = regexp.MustCompile(`(?m)^// Code generated .* DO NOT EDIT\.$`)
	moduleLine    = regexp.MustCompile(`(?m)^module\s+"?([^\s"]+)"?`)
)

type rule struct {
	byPackage    bool
	from, target string
	adr, text    string
}

type exception struct {
	file, target, text string
	used               bool
}

func TestEveryFileKeepsTheArchitectureDecisions(t *testing.T) {
	root := repositoryRoot(t)
	var problems []string
	rules := readRules(root, &problems)
	exceptions := readExceptions(root, &problems)
	modules := map[string]string{}

	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		name := d.Name()
		if d.IsDir() {
			if path != root && (name == "vendor" || name == "testdata" || strings.HasPrefix(name, ".") || strings.HasPrefix(name, "_")) {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(name, ".go") || len(rules) == 0 {
			return nil
		}
		file := filepath.ToSlash(mustRel(root, path))
		pkg := packageOf(root, filepath.Dir(path), modules)
		var applying []rule
		for _, r := range rules {
			if (!r.byPackage && strings.HasPrefix(file, r.from)) || (r.byPackage && within(pkg, r.from)) {
				applying = append(applying, r)
			}
		}
		if len(applying) == 0 {
			return nil
		}
		source, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if generated.Match(source) {
			return nil
		}
		fset := token.NewFileSet()
		parsed, err := parser.ParseFile(fset, path, source, parser.ImportsOnly)
		if err != nil {
			problems = append(problems, fmt.Sprintf("ARCH003 %s cannot be read as Go (%v), so no rule can be checked in it", file, err))
			return nil
		}
		for _, spec := range parsed.Imports {
			imported, _ := strconv.Unquote(spec.Path.Value)
			for _, r := range applying {
				if !within(imported, r.target) {
					continue
				}
				if e := find(exceptions, file, imported); e != nil {
					e.used = true
					continue
				}
				problems = append(problems, fmt.Sprintf(
					"ARCH001 %s:%d must not use %s (%s; rule '%s'). Fix the dependency; do not add an exception to make the test pass.",
					file, fset.Position(spec.Pos()).Line, imported, r.adr, r.text))
			}
		}
		return nil
	})
	if err != nil {
		t.Fatalf("cannot walk %s: %v", root, err)
	}
	for _, e := range exceptions {
		if !e.used {
			problems = append(problems, fmt.Sprintf(
				"ARCH002 The exception '%s' matches nothing any more: remove it from %s so the list only shrinks", e.text, exceptionsFile))
		}
	}
	sort.Strings(problems)
	for _, p := range problems {
		t.Error(p)
	}
}

func readRules(root string, problems *[]string) []rule {
	text, err := os.ReadFile(filepath.Join(root, rulesFile))
	if err != nil {
		*problems = append(*problems, fmt.Sprintf("ARCH003 no %s at the repository root %s", rulesFile, root))
		return nil
	}
	var rules []rule
	for _, line := range lines(string(text)) {
		m := ruleLine.FindStringSubmatch(line)
		switch {
		case m == nil:
			*problems = append(*problems, fmt.Sprintf(
				"ARCH003 '%s' is not a rule: write 'forbid path:<folder/> -> <import path>  # ADR-<n> <why>' or 'forbid pkg:<import path> -> ...'", line))
		case !strings.Contains(strings.ToUpper(m[4]), "ADR"):
			*problems = append(*problems, fmt.Sprintf("ARCH003 '%s' names no ADR after '#': every rule says which decision it enforces", line))
		default:
			rules = append(rules, rule{byPackage: m[1] == "pkg", from: m[2], target: m[3], adr: m[4], text: fmt.Sprintf("forbid %s:%s -> %s", m[1], m[2], m[3])})
		}
	}
	return rules
}

func readExceptions(root string, problems *[]string) []*exception {
	text, err := os.ReadFile(filepath.Join(root, exceptionsFile))
	if err != nil {
		return nil
	}
	var exceptions []*exception
	for _, line := range lines(string(text)) {
		m := exceptionLine.FindStringSubmatch(line)
		if m == nil {
			*problems = append(*problems, fmt.Sprintf(
				"ARCH003 '%s' is not an exception: write '<file from the repository root> -> <import path it uses>'", line))
			continue
		}
		exceptions = append(exceptions, &exception{file: m[1], target: m[2], text: m[1] + " -> " + m[2]})
	}
	return exceptions
}

func find(exceptions []*exception, file, imported string) *exception {
	for _, e := range exceptions {
		if e.file == file && e.target == imported {
			return e
		}
	}
	return nil
}

// within reports whether an import path is the target or a package under it.
func within(path, target string) bool {
	return path == target || strings.HasPrefix(path, strings.TrimSuffix(target, "/")+"/")
}

// packageOf is the import path of the package in dir, from the module line of the nearest go.mod at or above it.
func packageOf(root, dir string, modules map[string]string) string {
	for d := dir; ; d = filepath.Dir(d) {
		module, known := modules[d]
		if !known {
			if text, err := os.ReadFile(filepath.Join(d, "go.mod")); err == nil {
				if m := moduleLine.FindSubmatch(text); m != nil {
					module = string(m[1])
				}
			}
			modules[d] = module
		}
		if module != "" {
			rest := filepath.ToSlash(mustRel(d, dir))
			if rest == "." {
				return module
			}
			return module + "/" + rest
		}
		if d == root || d == filepath.Dir(d) {
			return ""
		}
	}
}

func lines(text string) []string {
	var out []string
	scanner := bufio.NewScanner(strings.NewReader(text))
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line != "" && !strings.HasPrefix(line, "#") {
			out = append(out, line)
		}
	}
	return out
}

func mustRel(base, path string) string {
	rel, err := filepath.Rel(base, path)
	if err != nil {
		panic(err)
	}
	return rel
}

func repositoryRoot(t *testing.T) string {
	if root := os.Getenv("ARCHITECTURE_REPOSITORY_ROOT"); root != "" {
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
			t.Fatal("no repository root above the test's folder; set ARCHITECTURE_REPOSITORY_ROOT")
		}
	}
}
