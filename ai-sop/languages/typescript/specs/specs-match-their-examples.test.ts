// The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly one
// scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
// scenarios while its spec still has open questions. It also holds the layout: every test in SPECS_FOLDER carries an
// example id, and every test file sits in a feature folder.
//
// A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
// open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions".
// A scenario is a test whose title starts with its example id: it('[ORD-1] when cancelled it is refunded in full', ...).
// The feature folder specs/order-cancellation (or OrderCancellation) belongs to order-cancellation.md.
// it.todo and test.todo prove nothing: an example with only a todo has no scenario.
//
// Copy this file to the root of SPECS_FOLDER; set SPEC_FOLDER and SPECS_FOLDER. Vitest as written; for Jest import `test`
// from '@jest/globals'. Nothing else changes.
import { test } from 'vitest';
import * as fs from 'fs';
import * as path from 'path';

/** The spec folder, from the repository root. */
const SPEC_FOLDER = 'docs/specs';
/** The folder of the scenarios, from the repository root: one sub-folder per feature. */
const SPECS_FOLDER = 'specs';

const EXAMPLE_ID = /^### Example (?<id>[A-Z][A-Z0-9]*-\d+):/gm;
const OPEN_QUESTION = /^- \[ \] (?<q>.+)$/gm;
const STATUS = /^Status:\s*(?<s>\w+)/m;
const TITLE_ID = /^\[(?<id>[A-Z][A-Z0-9]*-\d+)\] /;
const TEST_FILE = /\.(test|spec)\.[cm]?[jt]sx?$/;
const THIS_FILE = /^specs-match-their-examples\.(test|spec)\./;

interface Spec { name: string; status: string; examples: string[]; openQuestions: string[] }
interface Scenario { id: string; name: string; feature: string; proves: boolean }

test('every agreed example has one scenario and every scenario an example', () => {
  const root = repositoryRoot();
  const specs = readSpecs(root);
  const problems: string[] = [];
  const all = scenarios(root, problems);
  const proving = all.filter((s) => s.proves);

  for (const id of unique(proving.map((s) => s.id))) {
    const group = proving.filter((s) => s.id === id);
    if (group.length > 1)
      problems.push(`${id} is proved by ${group.length} scenarios (${group.map((s) => s.name).join(', ')}): one example, one scenario`);
    for (const s of group) {
      const home = specs.find((spec) => spec.examples.includes(id));
      if (!home) problems.push(`${s.name} proves ${id}, which no spec in ${SPEC_FOLDER} holds`);
      else if (home.name !== s.feature)
        problems.push(`${s.name} proves ${id} from ${home.name}.md, but sits in the feature folder for ${s.feature}.md`);
    }
  }

  for (const spec of specs) {
    const proved = proving.filter((s) => s.feature === spec.name);
    if (spec.openQuestions.length > 0 && (spec.status === 'Agreed' || proved.length > 0))
      problems.push(`${spec.name}.md has open questions (${spec.openQuestions.join('; ')}): answer them before it is agreed or built`);
    if (spec.status !== 'Agreed') continue;
    for (const id of spec.examples.filter((id) => !proving.some((s) => s.id === id)))
      problems.push(`${id} in ${spec.name}.md has no scenario`);
  }

  if (problems.length > 0) throw new Error('Specs and scenarios disagree:\n' + problems.join('\n'));
});

function readSpecs(root: string): Spec[] {
  const folder = path.join(root, SPEC_FOLDER);
  if (!fs.existsSync(folder)) return [];
  return fs.readdirSync(folder).filter((f) => f.endsWith('.md')).sort().map((f) => {
    const text = fs.readFileSync(path.join(folder, f), 'utf8');
    const at = text.indexOf('## Open questions');
    const openQuestions = at < 0 ? [] : matches(text.slice(at), OPEN_QUESTION, 'q').map((q) => q.trim());
    const status = STATUS.exec(text)?.groups?.s ?? 'Agreed';
    return { name: f.replace(/\.md$/, ''), status, examples: matches(text, EXAMPLE_ID, 'id'), openQuestions };
  });
}

/** Every test in SPECS_FOLDER; a test without an id, or a test file outside a feature folder, is a layout problem. */
function scenarios(root: string, problems: string[]): Scenario[] {
  const folder = path.join(root, SPECS_FOLDER);
  if (!fs.existsSync(folder)) return [];
  const found: Scenario[] = [];
  for (const file of testFiles(folder)) {
    const relative = path.relative(folder, file).split(path.sep);
    const shown = [SPECS_FOLDER, ...relative].join('/');
    if (relative.length === 1) {
      if (!THIS_FILE.test(relative[0]))
        problems.push(`${shown} is outside a feature folder: every scenario sits in ${SPECS_FOLDER}/<feature>/`);
      continue;
    }
    const feature = kebab(relative[0]);
    for (const call of testCalls(fs.readFileSync(file, 'utf8'))) {
      const where = `${shown}:${call.line}`;
      if (call.title === null) {
        problems.push(`${where} has a test whose title is not a plain string: write '[<ID>] ...' as its title`);
        continue;
      }
      const id = TITLE_ID.exec(call.title)?.groups?.id;
      if (!id) {
        problems.push(`${where} '${call.title}' carries no example id: start its title with the id, '[ORD-1] ...'`);
        continue;
      }
      found.push({ id, name: `${shown} '${call.title}'`, feature, proves: !call.todo });
    }
  }
  return found;
}

function testFiles(folder: string): string[] {
  const files: string[] = [];
  for (const entry of fs.readdirSync(folder, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    const full = path.join(folder, entry.name);
    if (entry.isDirectory() && entry.name !== 'node_modules') files.push(...testFiles(full));
    else if (entry.isFile() && TEST_FILE.test(entry.name)) files.push(full);
  }
  return files;
}

interface TestCall { title: string | null; todo: boolean; line: number }

const TEST_MODIFIERS = new Set(['only', 'skip', 'todo', 'fails', 'concurrent', 'sequential', 'fixme', 'each', 'for', 'skipIf', 'runIf']);
const CURRIED = new Set(['each', 'for', 'skipIf', 'runIf']);

/**
 * The it(...) and test(...) calls of a file, with modifiers (it.skip, test.each(table)(...)), read without running it.
 * A call counts as a test when its first argument is a string or it is given a function; `test.skip(condition)` inside a
 * test body is not one.
 */
function testCalls(source: string): TestCall[] {
  const code = maskCommentsAndStrings(source);
  const calls: TestCall[] = [];
  const call = /(?<![\w$.])(it|test)((?:\s*\.\s*[A-Za-z]+)*)\s*([(`])/g;
  for (let m = call.exec(code); m; m = call.exec(code)) {
    const modifiers = m[2].split('.').map((s) => s.trim()).filter((s) => s.length > 0);
    if (modifiers.some((x) => !TEST_MODIFIERS.has(x))) continue;
    let open = m.index + m[0].length - 1;
    if (modifiers.some((x) => CURRIED.has(x))) {
      open = skipSpaces(code, closing(code, open) + 1);
      if (code[open] !== '(') continue;
    } else if (code[open] === '`') continue;
    const close = closing(code, open);
    const args = code.slice(open + 1, close);
    const quote = /^\s*(['"`])/.exec(args);
    if (!quote && !/=>|\bfunction\b/.test(args)) continue;
    let title: string | null = null;
    if (quote) {
      const start = open + 1 + quote[0].length;
      title = source.slice(start, code.indexOf(quote[1], start));
    }
    calls.push({ title, todo: modifiers.includes('todo'), line: code.slice(0, m.index).split('\n').length });
  }
  return calls;
}

/** The source with the inside of comments and string literals blanked, so brackets and names in them are not read. */
function maskCommentsAndStrings(source: string): string {
  let out = '';
  let i = 0;
  const blank = (s: string) => s.replace(/[^\n]/g, ' ');
  while (i < source.length) {
    const c = source[i];
    const next = source[i + 1];
    if (c === '/' && next === '/') {
      const end = source.indexOf('\n', i);
      const stop = end < 0 ? source.length : end;
      out += blank(source.slice(i, stop));
      i = stop;
    } else if (c === '/' && next === '*') {
      const end = source.indexOf('*/', i + 2);
      const stop = end < 0 ? source.length : end + 2;
      out += blank(source.slice(i, stop));
      i = stop;
    } else if (c === '"' || c === "'" || c === '`') {
      let j = i + 1;
      while (j < source.length && source[j] !== c) j += source[j] === '\\' ? 2 : 1;
      out += c + blank(source.slice(i + 1, j)) + (j < source.length ? c : '');
      i = j + 1;
    } else {
      out += c;
      i += 1;
    }
  }
  return out;
}

/** The index of the bracket or backtick that closes the one at `open`. */
function closing(code: string, open: number): number {
  if (code[open] === '`') return code.indexOf('`', open + 1);
  let depth = 0;
  for (let i = open; i < code.length; i++) {
    if ('([{'.includes(code[i])) depth++;
    else if (')]}'.includes(code[i]) && --depth === 0) return i;
  }
  return code.length;
}

function skipSpaces(code: string, at: number): number {
  while (at < code.length && /\s/.test(code[at])) at++;
  return at;
}

function matches(text: string, pattern: RegExp, group: string): string[] {
  const found: string[] = [];
  pattern.lastIndex = 0;
  for (let m = pattern.exec(text); m; m = pattern.exec(text)) found.push(m.groups?.[group] ?? '');
  return found;
}

function unique(values: string[]): string[] {
  return values.filter((v, i) => values.indexOf(v) === i);
}

/** OrderCancellation, orderCancellation, order_cancellation and order-cancellation all read as order-cancellation. */
function kebab(name: string): string {
  return name
    .replace(/([a-z0-9])([A-Z])/g, '$1-$2')
    .replace(/([A-Z])([A-Z][a-z])/g, '$1-$2')
    .replace(/_/g, '-')
    .toLowerCase();
}

/** SPEC_REPOSITORY_ROOT, else the nearest folder above the working directory that holds .git. */
function repositoryRoot(): string {
  const fromEnvironment = process.env.SPEC_REPOSITORY_ROOT;
  if (fromEnvironment) return fromEnvironment;
  for (let dir = process.cwd(); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, '.git'))) return dir;
    if (path.dirname(dir) === dir) throw new Error('no repository root above the working directory; set SPEC_REPOSITORY_ROOT');
  }
}
