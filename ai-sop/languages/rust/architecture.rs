//! The architecture decisions as a test: "files under path P (or in module M) must not use X". The decisions are lines in
//! `architecture-rules.txt` at the repository root, each naming its ADR after `#`:
//!
//! ```text
//! forbid path:src/domain/ -> crate::store       # ADR-0002 the domain knows nothing of how it is stored
//! forbid path:src/domain/ -> sqlx               # ADR-0002 the domain knows nothing of how it is stored
//! forbid mod:crate::handlers -> std::process    # ADR-0005 handlers never start processes
//! ```
//!
//! `path:` matches files by their path from the repository root; `mod:` by the module the code sits in (`crate::a::b`,
//! inline modules included). The right-hand side is a path from a crate name (`std::process`, `sqlx`) or from `crate`
//! (`crate::store`). A use is any path in the code that falls under it: a `use` item, a path in a type, an expression, a
//! pattern, an attribute or a macro's arguments. `crate::`, `self::`, `super::` and names brought in by `use` are expanded
//! first, so `super::store::Db` and `Db` after `use crate::store::Db` are both `crate::store::Db`.
//!
//! A breach is reported as the longest path used (`std::fs::read`, not the `use std::fs;` that brought it in), with its
//! file and line: `ARCH001 src/domain/order.rs:12 must not use std::fs::read (ADR-0002 …)`.
//! Today's known breaches are lines in `architecture-exceptions.txt`, one per file and item
//! (`src/domain/order.rs -> std::fs::read`). An exception covers that item, its members, and the imports that lead to it,
//! in that file only: another item, or the same item in another file, still fails. An exception that matches nothing any
//! more is ARCH002, so the list can only shrink. A line that cannot be read, or an exception for a rule's whole target,
//! is ARCH003.
//!
//! Copy this file to `tests/architecture.rs` of one package (in a workspace, any one; it checks every `.rs` file under the
//! repository root, skipping `target` and hidden folders), with these dev-dependencies:
//!
//! ```toml
//! syn = { version = "3", features = ["full", "visit"] }
//! proc-macro2 = { version = "1", features = ["span-locations"] }
//! ```
//!
//! Not seen: a value of a forbidden type reached without naming its path (returned by a function of another module), and
//! code behind a glob import (the glob `use` itself is seen). Forbid the module that hands the value out as well, or make
//! the layer its own crate without the dependency, which the compiler checks.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use proc_macro2::{Spacing, TokenStream, TokenTree};
use syn::visit::{self, Visit};

const RULES_FILE: &str = "architecture-rules.txt";
const EXCEPTIONS_FILE: &str = "architecture-exceptions.txt";

#[test]
fn every_file_keeps_the_architecture_decisions() {
    let root = repository_root();
    let mut problems = Vec::new();
    let rules = read_rules(&root, &mut problems);
    let exceptions = read_exceptions(&root, &rules, &mut problems);
    let mut used = vec![false; exceptions.len()];
    let needs_every_file = rules.iter().any(|r| r.by_module);
    let mut breaches: BTreeMap<(String, usize), BTreeMap<Vec<String>, usize>> = BTreeMap::new();

    for path in rust_files(&root) {
        let file = relative(&root, &path);
        if !needs_every_file && !rules.iter().any(|r| file.starts_with(&r.from)) {
            continue;
        }
        let parsed = fs::read_to_string(&path).map_err(|e| e.to_string()).and_then(|s| syn::parse_file(&s).map_err(|e| e.to_string()));
        let syntax = match parsed {
            Ok(syntax) => syntax,
            Err(e) => {
                problems.push(format!("ARCH003 {file} cannot be read as Rust ({e}), so no rule can be checked in it"));
                continue;
            }
        };
        for found in uses(&file_module(&root, &path), &syntax) {
            for (index, rule) in rules.iter().enumerate() {
                if !rule.covers(&file, &found.module) || !within(&found.path, &rule.target) {
                    continue;
                }
                let mut excepted = false;
                for (i, e) in exceptions.iter().enumerate().filter(|(_, e)| e.file == file) {
                    if within(&found.path, &e.item) {
                        used[i] = true;
                        excepted = true;
                    } else if within(&e.item, &found.path) {
                        excepted = true; // the import that brings the excepted item in, as `use std::fs;` for `fs::read`
                    }
                }
                if !excepted {
                    breaches.entry((file.clone(), index)).or_default().entry(found.path.clone()).or_insert(found.line);
                }
            }
        }
    }

    for ((file, index), items) in &breaches {
        let rule = &rules[*index];
        for (item, line) in items {
            if items.keys().any(|other| other != item && within(other, item)) {
                continue; // an import, reported through the items used through it
            }
            problems.push(format!(
                "ARCH001 {file}:{line} must not use {} ({}; rule '{}'). Fix the dependency; do not add an exception to make the build pass.",
                item.join("::"),
                rule.adr,
                rule.text
            ));
        }
    }
    for (e, was_used) in exceptions.iter().zip(&used) {
        if !was_used {
            problems.push(format!(
                "ARCH002 The exception '{}' matches nothing any more: remove it from {EXCEPTIONS_FILE} so the list only shrinks",
                e.text
            ));
        }
    }

    assert!(problems.is_empty(), "Architecture decisions are broken:\n{}", problems.join("\n"));
}

struct Rule {
    by_module: bool,
    from: String,
    target: Vec<String>,
    adr: String,
    text: String,
}

impl Rule {
    fn covers(&self, file: &str, module: &[String]) -> bool {
        if self.by_module {
            within(module, &segments(&self.from))
        } else {
            file.starts_with(&self.from)
        }
    }
}

struct Exception {
    file: String,
    item: Vec<String>,
    text: String,
}

fn read_rules(root: &Path, problems: &mut Vec<String>) -> Vec<Rule> {
    let Ok(text) = fs::read_to_string(root.join(RULES_FILE)) else {
        problems.push(format!("ARCH003 no {RULES_FILE} at the repository root {}", root.display()));
        return Vec::new();
    };
    let mut rules = Vec::new();
    for line in lines(&text) {
        let unreadable = || {
            format!("ARCH003 '{line}' is not a rule: write 'forbid path:<folder/> -> <path>  # ADR-<n> <why>' or 'forbid mod:<module> -> …'")
        };
        let Some((rule, why)) = line.split_once('#') else {
            problems.push(format!("ARCH003 '{line}' names no ADR after '#': every rule says which decision it enforces"));
            continue;
        };
        let words: Vec<&str> = rule.split_whitespace().collect();
        let (scope, target) = match words.as_slice() {
            ["forbid", scope, "->", target] => (*scope, *target),
            _ => {
                problems.push(unreadable());
                continue;
            }
        };
        let Some((kind, from)) = scope.split_once(':').filter(|(k, f)| (*k == "path" || *k == "mod") && !f.is_empty()) else {
            problems.push(unreadable());
            continue;
        };
        let why = why.trim();
        if !why.to_ascii_uppercase().contains("ADR") {
            problems.push(format!("ARCH003 '{line}' names no ADR after '#': every rule says which decision it enforces"));
            continue;
        }
        rules.push(Rule {
            by_module: kind == "mod",
            from: from.to_string(),
            target: segments(target),
            adr: why.to_string(),
            text: format!("{scope} -> {target}"),
        });
    }
    rules
}

fn read_exceptions(root: &Path, rules: &[Rule], problems: &mut Vec<String>) -> Vec<Exception> {
    let Ok(text) = fs::read_to_string(root.join(EXCEPTIONS_FILE)) else {
        return Vec::new();
    };
    let mut exceptions = Vec::new();
    for line in lines(&text) {
        let entry = line.split_once('#').map_or(line, |(entry, _)| entry);
        let words: Vec<&str> = entry.split_whitespace().collect();
        let (file, item) = match words.as_slice() {
            [file, "->", item] => (*file, segments(item)),
            _ => {
                problems.push(format!("ARCH003 '{line}' is not an exception: write '<file from the repository root> -> <path it uses>'"));
                continue;
            }
        };
        if let Some(rule) = rules.iter().find(|r| within(&r.target, &item)) {
            problems.push(format!(
                "ARCH003 '{line}' excepts all of {}: list each item the file uses, one line each",
                rule.target.join("::")
            ));
            continue;
        }
        exceptions.push(Exception { file: file.to_string(), item, text: line.to_string() });
    }
    exceptions
}

fn lines(text: &str) -> impl Iterator<Item = &str> {
    text.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#'))
}

fn segments(path: &str) -> Vec<String> {
    path.trim_start_matches("::").split("::").map(str::to_string).collect()
}

/// `path` is `prefix` or starts with it, segment by segment.
fn within(path: &[String], prefix: &[String]) -> bool {
    path.len() >= prefix.len() && path[..prefix.len()] == *prefix
}

struct Found {
    module: Vec<String>,
    line: usize,
    path: Vec<String>,
}

fn uses(file_module: &[String], syntax: &syn::File) -> Vec<Found> {
    let mut names = Names { module: file_module.to_vec(), scopes: HashMap::new() };
    names.visit_file(syntax);
    let mut paths = Paths { module: file_module.to_vec(), scopes: names.scopes, found: Vec::new() };
    paths.visit_file(syntax);
    paths.found
}

/// What a module's names stand for: `use` imports (local name to path) and the items it declares.
#[derive(Default)]
struct Scope {
    imports: HashMap<String, Vec<String>>,
    items: HashSet<String>,
}

struct Names {
    module: Vec<String>,
    scopes: HashMap<Vec<String>, Scope>,
}

impl<'ast> Visit<'ast> for Names {
    fn visit_item(&mut self, item: &'ast syn::Item) {
        let ident = match item {
            syn::Item::Const(i) => Some(&i.ident),
            syn::Item::Enum(i) => Some(&i.ident),
            syn::Item::Fn(i) => Some(&i.sig.ident),
            syn::Item::Macro(i) => i.ident.as_ref(),
            syn::Item::Mod(i) => Some(&i.ident),
            syn::Item::Static(i) => Some(&i.ident),
            syn::Item::Struct(i) => Some(&i.ident),
            syn::Item::Trait(i) => Some(&i.ident),
            syn::Item::Type(i) => Some(&i.ident),
            syn::Item::Union(i) => Some(&i.ident),
            _ => None,
        };
        if let Some(ident) = ident {
            self.scopes.entry(self.module.clone()).or_default().items.insert(ident.to_string());
        }
        visit::visit_item(self, item);
    }

    fn visit_item_mod(&mut self, item: &'ast syn::ItemMod) {
        self.module.push(item.ident.to_string());
        visit::visit_item_mod(self, item);
        self.module.pop();
    }

    fn visit_item_use(&mut self, item: &'ast syn::ItemUse) {
        let mut imports = Vec::new();
        expand(&item.tree, &mut Vec::new(), &mut imports);
        let scope = self.scopes.entry(self.module.clone()).or_default();
        for (path, local, _) in imports {
            if let Some(local) = local {
                scope.imports.insert(local, path);
            }
        }
    }
}

/// Every import of a use tree: its path, the local name it brings in (none for a glob or `_`), and its line.
fn expand(tree: &syn::UseTree, prefix: &mut Vec<String>, out: &mut Vec<(Vec<String>, Option<String>, usize)>) {
    match tree {
        syn::UseTree::Path(p) => {
            prefix.push(p.ident.to_string());
            expand(&p.tree, prefix, out);
            prefix.pop();
        }
        syn::UseTree::Name(n) if n.ident == "self" => {
            out.push((prefix.clone(), prefix.last().cloned(), n.ident.span().start().line));
        }
        syn::UseTree::Name(n) => {
            let mut path = prefix.clone();
            path.push(n.ident.to_string());
            out.push((path, Some(n.ident.to_string()), n.ident.span().start().line));
        }
        syn::UseTree::Rename(r) => {
            let mut path = prefix.clone();
            if r.ident != "self" {
                path.push(r.ident.to_string());
            }
            let local = Some(r.rename.to_string()).filter(|l| l != "_");
            out.push((path, local, r.ident.span().start().line));
        }
        syn::UseTree::Glob(g) => {
            let mut path = prefix.clone();
            path.push("*".to_string());
            out.push((path, None, g.star_token.span.start().line));
        }
        syn::UseTree::Group(g) => {
            for tree in &g.items {
                expand(tree, prefix, out);
            }
        }
    }
}

struct Paths {
    module: Vec<String>,
    scopes: HashMap<Vec<String>, Scope>,
    found: Vec<Found>,
}

impl Paths {
    /// The path a written path stands for: `crate`, `self`, `super`, imported names and the module's own items expanded.
    fn resolve(&self, written: &[String]) -> Option<Vec<String>> {
        let first = written.first()?;
        let scope = self.scopes.get(&self.module);
        let mut path = match first.as_str() {
            "crate" => vec!["crate".to_string()],
            "Self" => return None,
            "self" | "super" => {
                let mut module = self.module.clone();
                let mut rest = written;
                if rest[0] == "self" {
                    rest = &rest[1..];
                }
                while rest.first().is_some_and(|s| s == "super") {
                    if module.len() > 1 {
                        module.pop();
                    }
                    rest = &rest[1..];
                }
                module.extend(rest.iter().cloned());
                return Some(module);
            }
            _ => match scope.and_then(|s| s.imports.get(first)) {
                Some(imported) => imported.clone(),
                None if written.len() > 1 && scope.is_some_and(|s| s.items.contains(first)) => {
                    let mut path = self.module.clone();
                    path.push(first.clone());
                    path
                }
                None => vec![first.clone()],
            },
        };
        path.extend(written[1..].iter().cloned());
        Some(path)
    }

    fn record(&mut self, written: Vec<String>, line: usize) {
        if let Some(path) = self.resolve(&written) {
            self.found.push(Found { module: self.module.clone(), line, path });
        }
    }

    fn record_tokens(&mut self, tokens: TokenStream) {
        let tokens: Vec<TokenTree> = tokens.into_iter().collect();
        let mut i = 0;
        while i < tokens.len() {
            match &tokens[i] {
                TokenTree::Group(group) => {
                    self.record_tokens(group.stream());
                    i += 1;
                }
                TokenTree::Ident(ident) => {
                    let line = ident.span().start().line;
                    let mut written = vec![ident.to_string()];
                    let mut j = i + 1;
                    while let (Some(TokenTree::Punct(a)), Some(TokenTree::Punct(b)), Some(TokenTree::Ident(next))) =
                        (tokens.get(j), tokens.get(j + 1), tokens.get(j + 2))
                    {
                        if a.as_char() != ':' || a.spacing() != Spacing::Joint || b.as_char() != ':' {
                            break;
                        }
                        written.push(next.to_string());
                        j += 3;
                    }
                    if written.len() > 1 {
                        self.record(written, line);
                    }
                    i = j;
                }
                _ => i += 1,
            }
        }
    }
}

impl<'ast> Visit<'ast> for Paths {
    fn visit_item_mod(&mut self, item: &'ast syn::ItemMod) {
        self.module.push(item.ident.to_string());
        visit::visit_item_mod(self, item);
        self.module.pop();
    }

    fn visit_item_use(&mut self, item: &'ast syn::ItemUse) {
        let mut imports = Vec::new();
        expand(&item.tree, &mut Vec::new(), &mut imports);
        for (path, _, line) in imports {
            if item.leading_colon.is_some() || path.first().is_some_and(|f| f == "crate" || f == "self" || f == "super") {
                self.record(path, line);
            } else {
                // `use x::…` starts at a crate or at an item of this module, never at another import.
                let local_item = path.len() > 1 && self.scopes.get(&self.module).is_some_and(|s| s.items.contains(&path[0]));
                let full = if local_item { self.module.iter().cloned().chain(path).collect() } else { path };
                self.found.push(Found { module: self.module.clone(), line, path: full });
            }
        }
    }

    fn visit_path(&mut self, path: &'ast syn::Path) {
        let written: Vec<String> = path.segments.iter().map(|s| s.ident.to_string()).collect();
        let line = path.segments.first().map_or(0, |s| s.ident.span().start().line);
        if path.leading_colon.is_some() {
            self.found.push(Found { module: self.module.clone(), line, path: written });
        } else {
            self.record(written, line);
        }
        visit::visit_path(self, path);
    }

    fn visit_macro(&mut self, mac: &'ast syn::Macro) {
        self.record_tokens(mac.tokens.clone());
        visit::visit_macro(self, mac);
    }
}

/// The module a file is, from where it sits in its package: `src/lib.rs` and `src/main.rs` are `crate`,
/// `src/store/db.rs` is `crate::store::db`, `tests/specs/main.rs` is `crate` of its test.
fn file_module(root: &Path, file: &Path) -> Vec<String> {
    let mut package = file.parent();
    while let Some(dir) = package {
        if dir.join("Cargo.toml").is_file() || dir == root {
            break;
        }
        package = dir.parent();
    }
    let Some(package) = package else { return vec!["crate".to_string()] };
    let mut parts: Vec<String> = file
        .strip_prefix(package)
        .unwrap_or(file)
        .components()
        .map(|c| c.as_os_str().to_string_lossy().into_owned())
        .collect();
    let mut module = vec!["crate".to_string()];
    if parts.len() < 2 {
        return module;
    }
    let target = parts.remove(0);
    let separate_crates = match target.as_str() {
        "src" if parts[0] == "bin" => {
            parts.remove(0);
            true
        }
        "src" => false,
        "tests" | "benches" | "examples" => true,
        _ => return module,
    };
    if separate_crates {
        if parts.len() == 1 {
            return module;
        }
        parts.remove(0);
    }
    if let Some(last) = parts.pop().filter(|l| !matches!(l.as_str(), "lib.rs" | "main.rs" | "mod.rs")) {
        parts.push(last.trim_end_matches(".rs").to_string());
    }
    module.extend(parts);
    module
}

fn rust_files(root: &Path) -> Vec<PathBuf> {
    let mut files = Vec::new();
    let mut folders = vec![root.to_path_buf()];
    while let Some(folder) = folders.pop() {
        let Ok(entries) = fs::read_dir(&folder) else { continue };
        for entry in entries.flatten() {
            let path = entry.path();
            let name = entry.file_name().to_string_lossy().into_owned();
            if path.is_dir() {
                if !name.starts_with('.') && name != "target" && !path.join("CACHEDIR.TAG").exists() {
                    folders.push(path);
                }
            } else if name.ends_with(".rs") {
                files.push(path);
            }
        }
    }
    files.sort();
    files
}

fn relative(root: &Path, path: &Path) -> String {
    path.strip_prefix(root).unwrap_or(path).to_string_lossy().replace('\\', "/")
}

fn repository_root() -> PathBuf {
    if let Some(root) = std::env::var_os("ARCHITECTURE_REPOSITORY_ROOT").filter(|r| !r.is_empty()) {
        return PathBuf::from(root);
    }
    let start = Path::new(env!("CARGO_MANIFEST_DIR"));
    start
        .ancestors()
        .find(|dir| dir.join(".git").exists())
        .unwrap_or_else(|| panic!("no repository root above {}; set ARCHITECTURE_REPOSITORY_ROOT", start.display()))
        .to_path_buf()
}
