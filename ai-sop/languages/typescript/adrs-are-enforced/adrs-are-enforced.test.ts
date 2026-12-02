// Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in ADR_FOLDER
// and its status in any common form ("Status: Accepted", "**Status:** Accepted", a "## Status" heading, a
// "| Status | Accepted |" table row, or "status:" in front matter); an ADR whose status cannot be read fails. For an
// accepted one, takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own format, under its file
// name in the register REGISTER, of the form "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a
// path does not exist ("path:line" and "path#Name" are read as "path"), or a review-only line gives no reason. Proposed
// and superseded decisions are not checked.
// Copy this file into the existing tests and set ADR_FOLDER. Vitest as written; for Jest import `test` from
// '@jest/globals'. Nothing else changes.
import { test } from 'vitest';
import * as fs from 'fs';
import * as path from 'path';

/** The ADR folder, from the repository root. */
const ADR_FOLDER = 'docs/adr';
/** The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines. */
const REGISTER = 'enforced-by.md';

const KINDS = ['compile', 'analyzer', 'architecture-test', 'behaviour-test', 'review-only'];
const LINE = /^- `(?<kind>[a-z-]+)`:\s*(?<rest>.*)$/;
const FIRST_PATH = /^`(?<path>[^`]+)`/;

test('every accepted decision names an enforcement that exists', () => {
  const root = repositoryRoot();
  const folder = path.join(root, ADR_FOLDER);
  if (!fs.existsSync(folder)) throw new Error(`no ADR folder at ${ADR_FOLDER}: set ADR_FOLDER at the top of this test`);

  const problems: string[] = [];
  const registerPath = path.join(folder, REGISTER);
  const register = fs.existsSync(registerPath) ? fs.readFileSync(registerPath, 'utf8') : '';
  const adrs = fs.readdirSync(folder).filter((f) => f.endsWith('.md')).sort()
    .filter((f) => f !== REGISTER && f.toLowerCase() !== 'readme.md' && !f.toLowerCase().startsWith('template'));
  for (const name of adrs) {
    const text = fs.readFileSync(path.join(folder, name), 'utf8');
    const status = statusOf(text);
    if (status === null) {
      problems.push(`${name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)`);
      continue;
    }
    if (!status.startsWith('accepted')) continue;

    let lines = section(text, 'Enforced by');
    if (lines.length === 0) lines = section(register, name);
    if (lines.length === 0) {
      problems.push(`${name}: accepted, but no line under '## Enforced by'`);
      continue;
    }
    for (const line of lines) {
      const m = LINE.exec(line);
      if (!m?.groups) {
        problems.push(`${name}: '${line}' is not '- \`kind\`: \`path\` ...'`);
        continue;
      }
      const kind = m.groups.kind;
      const rest = m.groups.rest.trim();
      if (!KINDS.includes(kind)) {
        problems.push(`${name}: unknown kind '${kind}' (one of ${KINDS.join(', ')})`);
        continue;
      }
      if (kind === 'review-only') {
        if (rest.length < 20 || rest.toLowerCase().includes('not yet enforced'))
          problems.push(`${name}: review-only needs the reason no check can decide it and what a reviewer looks for`);
        continue;
      }
      const named = FIRST_PATH.exec(rest);
      if (!named?.groups) {
        problems.push(`${name}: '${kind}' names no file or setting in backticks`);
        continue;
      }
      const file = named.groups.path.replace(/[:#].*$/, '');
      if (!fs.existsSync(path.join(root, file))) problems.push(`${name}: '${kind}' names ${file}, which does not exist`);
    }
  }

  if (problems.length > 0) throw new Error('Decisions without a working enforcement:\n' + problems.join('\n'));
});

/** The "- " lines under the level-2 heading `heading`, up to the next "## " heading. */
function section(text: string, heading: string): string[] {
  const lines = text.split(/\r?\n/);
  const start = lines.findIndex((l) => l.startsWith('## ') && l.slice(3).trim() === heading);
  if (start < 0) return [];
  const body: string[] = [];
  for (const line of lines.slice(start + 1)) {
    if (line.startsWith('## ')) break;
    if (line.startsWith('- ')) body.push(line.trimEnd());
  }
  return body;
}

/** The status in any common form, lower-cased, or null when none can be read. */
function statusOf(text: string): string | null {
  const inline = /^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}([A-Za-z]+)/im.exec(text); // Status: X, **Status:** X, **Status**: X
  if (inline) return inline[1].toLowerCase();
  const row = /^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}([A-Za-z]+)/im.exec(text); // a table row: | **Status** | Accepted |
  if (row) return row[1].toLowerCase();
  const heading = /^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}([A-Za-z]+)/im.exec(text); // ## Status, then the value on its own line
  if (heading) return heading[1].toLowerCase();
  const frontMatter = /^---[ \t]*\r?\n([\s\S]*?)^---/m.exec(text); // status: in front matter
  if (frontMatter && frontMatter.index === 0) {
    const value = /^status:\s*"?([A-Za-z]+)/im.exec(frontMatter[1]);
    if (value) return value[1].toLowerCase();
  }
  return null;
}

/** ADR_REPOSITORY_ROOT, else the nearest folder above the working directory that holds .git. */
function repositoryRoot(): string {
  const fromEnvironment = process.env.ADR_REPOSITORY_ROOT;
  if (fromEnvironment) return fromEnvironment;
  for (let dir = process.cwd(); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, '.git'))) return dir;
    if (path.dirname(dir) === dir) throw new Error('no repository root above the working directory; set ADR_REPOSITORY_ROOT');
  }
}
