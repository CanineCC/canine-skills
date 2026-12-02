#!/usr/bin/env python3
"""The gate of a control: accepts or rejects a change by measuring it, instead of a person reviewing it.

A control is a folder of cases the working agent cannot read (kept outside its reach, fetched only where the gate runs),
with a manifest.json naming every case and its kind:

    {"kind": "dependency updates",
     "cases": {"Control.Recall.finds_the_vulnerable_version": "recall",
               "Control.Noise.leaves_a_pinned_version_alone": "noise"}}

- recall: a case with a known right answer the work should get right;
- noise: a case where the right action is to do nothing, or to stop and ask. Passing it means the work did NOT act.

The cases are run as tests by the project's own framework on the code BEFORE the change and AFTER it, each run writing
JUnit XML (case id = "<classname>.<name>"). The gate compares the two and fails CLOSED. It rejects when:
- the control's files differ from the digest registered in the lock file (the control was changed without approval);
- a run is unreadable, or a case of the manifest is missing from a run (not run, or skipped);
- a noise case fails after the change;
- a recall case that passed before fails after;
- with --require-progress, no recall case passes after that failed before.

    gate.py register --control <dir> --lock <file>     # write the lock: done by the person, when the control is fixed
    gate.py --control <dir> --lock <file> --before before.xml --after after.xml [--require-progress]

Exit 0 and ACCEPT, or exit 1 and REJECT with every reason. Standard library only.
"""
import argparse
import hashlib
import json
import pathlib
import sys
import xml.etree.ElementTree as ET


def digest(control: pathlib.Path) -> str:
    h = hashlib.sha256()
    for f in sorted(p for p in control.rglob('*') if p.is_file()):
        h.update(f.relative_to(control).as_posix().encode() + b'\0' + f.read_bytes() + b'\0')
    return h.hexdigest()


def results(path: pathlib.Path) -> dict[str, bool]:
    """Case id -> passed. A case reported more than once (parameterised rows) passes only if every row passed; a skipped
    case is not a pass."""
    root = ET.parse(path).getroot()
    out: dict[str, bool] = {}
    for case in root.iter('testcase'):
        cls, name = case.get('classname', ''), case.get('name', '')
        key = f'{cls}.{name}' if cls else name
        passed = not any(child.tag in ('failure', 'error', 'skipped') for child in case)
        out[key] = out.get(key, True) and passed
    return out


def judge(manifest: dict, before: dict[str, bool], after: dict[str, bool], require_progress: bool) -> list[str]:
    reasons = []
    cases = manifest.get('cases', {})
    if not cases:
        reasons.append('the manifest names no cases')
    for case, kind in cases.items():
        if kind not in ('recall', 'noise'):
            reasons.append(f'{case}: kind "{kind}" is neither recall nor noise')
        for label, run in (('before', before), ('after', after)):
            if case not in run:
                reasons.append(f'{case}: not run {label} the change')
    for case, kind in cases.items():
        if kind == 'noise' and after.get(case) is False:
            reasons.append(f'{case}: a noise case (the right action is none, or to ask) fails after the change')
        if kind == 'recall' and before.get(case) is True and after.get(case) is False:
            reasons.append(f'{case}: passed before the change and fails after it')
    recall = [c for c, k in cases.items() if k == 'recall']
    gained = [c for c in recall if before.get(c) is False and after.get(c) is True]
    if require_progress and not gained:
        reasons.append('no progress: no recall case passes after the change that failed before')
    return reasons


def main(argv: list[str]) -> int:
    if argv[:1] == ['register']:
        p = argparse.ArgumentParser(prog='gate.py register')
        p.add_argument('--control', required=True, type=pathlib.Path)
        p.add_argument('--lock', required=True, type=pathlib.Path)
        a = p.parse_args(argv[1:])
        a.lock.write_text(digest(a.control) + '\n')
        print(f'registered {a.control} as {a.lock.read_text().strip()}')
        return 0

    p = argparse.ArgumentParser(prog='gate.py')
    p.add_argument('--control', required=True, type=pathlib.Path)
    p.add_argument('--lock', required=True, type=pathlib.Path)
    p.add_argument('--before', required=True, type=pathlib.Path)
    p.add_argument('--after', required=True, type=pathlib.Path)
    p.add_argument('--require-progress', action='store_true')
    a = p.parse_args(argv)

    reasons = []
    try:
        registered = a.lock.read_text().strip()
        if digest(a.control) != registered:
            reasons.append(f'the control in {a.control} changed since it was registered in {a.lock}: '
                           'a change to the control needs the person\'s approval and a new registration')
        manifest = json.loads((a.control / 'manifest.json').read_text())
        before, after = results(a.before), results(a.after)
    except (OSError, ValueError, ET.ParseError) as e:
        print(f'REJECT\n- the measurement could not be read: {e}')
        return 1

    reasons += judge(manifest, before, after, a.require_progress)
    recall = [c for c, k in manifest.get('cases', {}).items() if k == 'recall']
    noise = [c for c, k in manifest.get('cases', {}).items() if k == 'noise']
    summary = (f'{manifest.get("kind", "control")}: recall {sum(before.get(c) is True for c in recall)} -> '
               f'{sum(after.get(c) is True for c in recall)} of {len(recall)}, noise held '
               f'{sum(after.get(c) is True for c in noise)} of {len(noise)}')
    if reasons:
        print('REJECT  ' + summary + '\n' + '\n'.join(f'- {r}' for r in reasons))
        return 1
    print('ACCEPT  ' + summary)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
