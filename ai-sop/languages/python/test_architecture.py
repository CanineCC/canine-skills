"""The import contracts hold: a breach of an architecture decision fails the test run, naming the decision.

Runs import-linter (lint-imports) on CONFIG. Each contract there is named after its ADR, today's breaches are its
ignore_imports, one line per module and import, and an ignore that matches nothing any more fails too, so the list can
only shrink. Copy this file into the existing test folder; set CONFIG if the contracts are not in pyproject.toml.
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

# The file that holds the import contracts, from the repository root.
CONFIG = "pyproject.toml"


def test_imports_keep_the_architecture_decisions() -> None:
    root = repository_root()
    lint_imports = shutil.which("lint-imports", path=str(Path(sys.executable).parent)) or shutil.which("lint-imports")
    assert lint_imports, "lint-imports is not installed: add import-linter to the test dependencies"
    result = subprocess.run(
        [lint_imports, "--no-cache", "--no-logo", CONFIG], cwd=root, capture_output=True, text=True, check=False
    )
    if result.returncode != 0:
        pytest.fail(
            "An architecture decision is broken. Fix the import; do not add an ignore to make it pass.\n"
            + result.stdout
            + result.stderr,
            pytrace=False,
        )


def repository_root() -> Path:
    from_environment = os.environ.get("ADR_REPOSITORY_ROOT")
    if from_environment:
        return Path(from_environment)
    for folder in Path(__file__).resolve().parents:
        if (folder / ".git").exists():
            return folder
    raise RuntimeError("no repository root above the test's folder; set ADR_REPOSITORY_ROOT")
