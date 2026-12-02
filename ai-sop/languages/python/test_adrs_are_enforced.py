"""Every accepted architecture decision names what enforces it, and what it names exists.

Reads each ADR in ADR_FOLDER and its status in any common form ("Status: Accepted", "**Status:** Accepted",
a "## Status" heading, a "| Status | Accepted |" table row, or "status:" in front matter); an ADR whose status cannot
be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own
format, under its file name in the register REGISTER, of the form "- `kind`: `path` ...", and fails when there are
none, a kind is unknown, a path does not exist, or a review-only line gives no reason. Proposed and superseded
decisions are not checked.
Copy this file into the existing test folder and set ADR_FOLDER.
"""

import os
import re
from pathlib import Path

# The ADR folder, from the repository root.
ADR_FOLDER = "docs/adr"

# The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
REGISTER = "enforced-by.md"

KINDS = ("compile", "analyzer", "architecture-test", "behaviour-test", "review-only")
LINE = re.compile(r"^- `(?P<kind>[a-z-]+)`:\s*(?P<rest>.*)$")
FIRST_PATH = re.compile(r"^`(?P<path>[^`]+)`")
STATUS_FORMS = [
    re.compile(p, re.MULTILINE | re.DOTALL | re.IGNORECASE)
    for p in (
        r"^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}(?P<s>[A-Za-z]+)",  # Status: X, **Status:** X, **Status**: X
        r"^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}(?P<s>[A-Za-z]+)",  # ## Status, then the value on its own line
        r"^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}(?P<s>[A-Za-z]+)",  # a table row: | **Status** | Accepted |
        r"\A---\s*$.*?^status:\s*\"?(?P<s>[A-Za-z]+)",  # front matter
    )
]


def test_every_accepted_decision_names_an_enforcement_that_exists() -> None:
    root = repository_root()
    folder = root / ADR_FOLDER
    assert folder.is_dir(), f"no ADR folder at {ADR_FOLDER}: set ADR_FOLDER at the top of this test"

    problems: list[str] = []
    register_path = folder / REGISTER
    register = register_path.read_text(encoding="utf-8") if register_path.is_file() else ""
    for adr in sorted(folder.glob("*.md")):
        name = adr.name
        if name == REGISTER or name.lower() == "readme.md" or name.lower().startswith("template"):
            continue
        text = adr.read_text(encoding="utf-8")
        status = status_of(text)
        if status is None:
            problems.append(f"{name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)")
            continue
        if not status.startswith("accepted"):
            continue

        lines = section(text, "Enforced by") or section(register, re.escape(name))
        if not lines:
            problems.append(f"{name}: accepted, but no line under '## Enforced by'")
            continue
        for line in lines:
            m = LINE.match(line)
            if not m:
                problems.append(f"{name}: '{line}' is not '- `kind`: `path` ...'")
                continue
            kind, rest = m["kind"], m["rest"].strip()
            if kind not in KINDS:
                problems.append(f"{name}: unknown kind '{kind}' (one of {', '.join(KINDS)})")
                continue
            if kind == "review-only":
                if len(rest) < 20 or "not yet enforced" in rest.lower():
                    problems.append(
                        f"{name}: review-only needs the reason no check can decide it and what a reviewer looks for"
                    )
                continue
            path = FIRST_PATH.match(rest)
            if not path:
                problems.append(f"{name}: '{kind}' names no file or setting in backticks")
                continue
            file = re.sub(r"[:#].*$", "", path["path"])
            if not (root / file).exists():
                problems.append(f"{name}: '{kind}' names {file}, which does not exist")

    assert not problems, "Decisions without a working enforcement:\n" + "\n".join(problems)


def section(text: str, heading: str) -> list[str]:
    """The "- " lines under the level-2 heading whose text matches heading (a regex)."""
    found = re.search(rf"^## {heading}\s*$(?P<body>.*?)(?=^## |\Z)", text, re.MULTILINE | re.DOTALL)
    if not found:
        return []
    return [line.rstrip() for line in found["body"].split("\n") if line.startswith("- ")]


def status_of(text: str) -> str | None:
    """The status in any common form, lower-cased, or None when none can be read."""
    for form in STATUS_FORMS:
        m = form.search(text)
        if m:
            return m["s"].lower()
    return None


def repository_root() -> Path:
    from_environment = os.environ.get("ADR_REPOSITORY_ROOT")
    if from_environment:
        return Path(from_environment)
    for folder in Path(__file__).resolve().parents:
        if (folder / ".git").exists():
            return folder
    raise RuntimeError("no repository root above the test's folder; set ADR_REPOSITORY_ROOT")
