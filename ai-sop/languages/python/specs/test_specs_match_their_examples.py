"""The specs and their scenarios agree, so "done" can be checked.

Every example of an agreed spec is proved by exactly one scenario, every scenario proves an example that exists, in the
spec of its own feature folder, and no feature has scenarios while its spec still has open questions. The layout holds
too: every test in the specs package carries an example id, and every scenario sits in a feature folder.

A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a test function
in a feature folder of the specs package (the folder holding this file) marked @pytest.mark.example("ORD-1"); the
feature folder order_cancellation belongs to order-cancellation.md.
Copy this file into the root of the specs package; set SPEC_FOLDER.
"""

import ast
import os
import re
from dataclasses import dataclass
from pathlib import Path

# The spec folder, from the repository root.
SPEC_FOLDER = "docs/specs"

EXAMPLE_ID = re.compile(r"^### Example (?P<id>[A-Z][A-Z0-9]*-\d+):", re.MULTILINE)
OPEN_QUESTION = re.compile(r"^- \[ \] (?P<q>.+)$", re.MULTILINE)
STATUS = re.compile(r"^Status:\s*(?P<s>\w+)", re.MULTILINE)
SPECS_PACKAGE = Path(__file__).resolve().parent


@dataclass(frozen=True)
class Spec:
    name: str
    status: str
    examples: list[str]
    open_questions: list[str]


@dataclass(frozen=True)
class Scenario:
    id: str
    name: str
    feature: str


def test_every_agreed_example_has_one_scenario_and_every_scenario_an_example() -> None:
    specs = read_specs()
    problems: list[str] = []
    scenarios = read_scenarios(problems)

    for example_id in sorted({s.id for s in scenarios}):
        group = [s for s in scenarios if s.id == example_id]
        if len(group) > 1:
            names = ", ".join(s.name for s in group)
            problems.append(f"{example_id} is proved by {len(group)} scenarios ({names}): one example, one scenario")
        for s in group:
            home = next((spec for spec in specs if example_id in spec.examples), None)
            if home is None:
                problems.append(f"{s.name} proves {example_id}, which no spec in {SPEC_FOLDER} holds")
            elif home.name != s.feature:
                problems.append(
                    f"{s.name} proves {example_id} from {home.name}.md, "
                    f"but sits in the feature folder for {s.feature}.md"
                )

    for spec in specs:
        proved = [s for s in scenarios if s.feature == spec.name]
        if spec.open_questions and (spec.status == "Agreed" or proved):
            problems.append(
                f"{spec.name}.md has open questions ({'; '.join(spec.open_questions)}): "
                "answer them before it is agreed or built"
            )
        if spec.status != "Agreed":
            continue
        for example_id in spec.examples:
            if not any(s.id == example_id for s in scenarios):
                problems.append(f"{example_id} in {spec.name}.md has no scenario")

    assert not problems, "Specs and scenarios disagree:\n" + "\n".join(problems)


def read_specs() -> list[Spec]:
    folder = repository_root() / SPEC_FOLDER
    if not folder.is_dir():
        return []
    specs = []
    for file in sorted(folder.glob("*.md")):
        text = file.read_text(encoding="utf-8")
        start = text.find("## Open questions")
        questions = [m["q"].strip() for m in OPEN_QUESTION.finditer(text[start:])] if start >= 0 else []
        status = m["s"] if (m := STATUS.search(text)) else "Agreed"
        specs.append(Spec(file.stem, status, [e["id"] for e in EXAMPLE_ID.finditer(text)], questions))
    return specs


def read_scenarios(problems: list[str]) -> list[Scenario]:
    """Every test in the specs package, read from its source: the example id it carries and its feature folder."""
    scenarios: list[Scenario] = []
    for file in sorted(SPECS_PACKAGE.rglob("*.py")):
        if not (file.name.startswith("test_") or file.name.endswith("_test.py")) or file == Path(__file__).resolve():
            continue
        relative = file.relative_to(SPECS_PACKAGE)
        feature = relative.parts[0].replace("_", "-").lower() if len(relative.parts) > 1 else None
        for name, function in collected_functions(ast.parse(file.read_text(encoding="utf-8"))):
            where = f"{relative.as_posix()}::{name}"
            ids = example_ids(function)
            if not ids:
                problems.append(f'{where} carries no example id: mark it @pytest.mark.example("<ID>")')
                continue
            if feature is None:
                problems.append(f"{where} is a scenario outside a feature folder: move it into the folder of its spec")
                continue
            if len(ids) > 1:
                problems.append(f"{where} carries {len(ids)} example ids ({', '.join(ids)}): one scenario, one example")
            scenarios.extend(Scenario(i, where, feature) for i in ids)
    return scenarios


def collected_functions(module: ast.Module) -> list[tuple[str, ast.FunctionDef | ast.AsyncFunctionDef]]:
    """The functions pytest collects by default: test* at module level and in Test* classes."""
    found = []
    for node in module.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith("test"):
            found.append((node.name, node))
        elif isinstance(node, ast.ClassDef) and node.name.startswith("Test"):
            for member in node.body:
                if isinstance(member, (ast.FunctionDef, ast.AsyncFunctionDef)) and member.name.startswith("test"):
                    found.append((f"{node.name}::{member.name}", member))
    return found


def example_ids(function: ast.FunctionDef | ast.AsyncFunctionDef) -> list[str]:
    """The ids of @pytest.mark.example("ID") (or @mark.example("ID")) on the function."""
    ids = []
    for decorator in function.decorator_list:
        if not (isinstance(decorator, ast.Call) and isinstance(decorator.func, ast.Attribute)):
            continue
        marker = decorator.func
        on_mark = (isinstance(marker.value, ast.Attribute) and marker.value.attr == "mark") or (
            isinstance(marker.value, ast.Name) and marker.value.id == "mark"
        )
        if marker.attr == "example" and on_mark and decorator.args and isinstance(decorator.args[0], ast.Constant):
            ids.append(str(decorator.args[0].value))
    return ids


def repository_root() -> Path:
    from_environment = os.environ.get("SPEC_REPOSITORY_ROOT")
    if from_environment:
        return Path(from_environment)
    for folder in Path(__file__).resolve().parents:
        if (folder / ".git").exists():
            return folder
    raise RuntimeError("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT")
