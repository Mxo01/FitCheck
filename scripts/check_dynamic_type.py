#!/usr/bin/env python3
"""Fail a new fixed text size unless it scales or explains why it cannot.

Every text style in Fit Check scales with the system text size. The mechanism is
`@ScaledMetric` — a size that grows with the user's setting while keeping the
same number of points at the default one:

    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17

    .font(.system(size: labelSize, weight: .semibold))

A point size that does not scale — a literal in `.system(size:)`, an unlabelled
`.system(17)`, `.custom(_:size:)` without `relativeTo:`, in
`Font.system(size:)`, or in `UIFont.systemFont(ofSize:)`, or arithmetic rooted in
one — stays small for anyone using a larger setting, which is the defect #15
exists to remove and this check exists to keep removed. An identifier counts as
scaled only when its `@ScaledMetric` declaration is in the same file: a name
imported from elsewhere is a literal in disguise. A constant factor on a scaled
value (`labelSize * 0.9`) still grows with the text size and passes.
`.font(.custom(_:size:relativeTo:))`, `.custom(_:fixedSize:)` and the semantic
styles (`.body`, `.title3`, `.caption`) need no measuring and are never
offences: only a `size:` without a `relativeTo:` pins a custom face to one number.

An exception is a reason on the line itself, never an entry in a per-file
allowlist: a screen cannot be quietly exempted, only argued for where it is
written.

The self-test replays the fixtures under `scripts/tests`. Its manifest is read
through one validated path, so a corrupted `cases.json` is refused with the
script's own message and the usage exit code instead of a traceback.

Run it as CI does, from the repository root:

    python3 scripts/check_dynamic_type.py --paths FitCheck
    python3 scripts/check_dynamic_type.py --self-test
"""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import re
import shutil
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional, Pattern, Sequence

SWIFT_SUFFIX = ".swift"
DEFAULT_PATH = "FitCheck"

TESTS_DIRECTORY = Path(__file__).resolve().parent / "tests"
CASES_FILE_NAME = "cases.json"
FIXTURES_DIRECTORY_NAME = "fixtures"

EXCEPTION_COMMENT = "// dynamic-type-ok:"

SCENARIO_SCAN = "scan"
SCENARIO_CORRUPT_MANIFEST = "corrupt-manifest"

IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")

# A value is fixed at its base when it opens with a number — `17`, `17 * 0.62`,
# `(17) / 2` — however it is parenthesised or signed.
NUMERIC_LITERAL = re.compile(r"^(?:\d|\.\d)")

# A leading `label:` means the argument is named, so the syntax is one this
# check does not measure; only a positional value is judged by position.
LABELLED_ARGUMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\s*:")

SIZE_LABEL = re.compile(r"\bsize\s*:")
RELATIVE_TO_LABEL = re.compile(r"\brelativeTo\s*:")

# The property a `@ScaledMetric` attribute introduces, whether the `var` sits on
# the same line or the line after, and whatever access level precedes it.
SCALED_METRIC_ATTRIBUTE = re.compile(r"@ScaledMetric\b(?:\([^)]*\))?")
DECLARED_PROPERTY = re.compile(r"\bvar\s+([A-Za-z_][A-Za-z0-9_]*)")
DECLARATION_LOOKAHEAD = 200

JUSTIFICATION = re.compile(r"//\s*dynamic-type-ok:(?P<reason>.*)$")

OFFENCE_TEMPLATE = (
    "{path}:{line}: fixed size {size} — scale it with @ScaledMetric, or explain "
    f"with {EXCEPTION_COMMENT} …"
)

EXIT_CLEAN = 0
EXIT_OFFENCES = 1
EXIT_USAGE = 2


class ManifestError(Exception):
    """The self-test manifest, or the fixture it names, is unusable."""


@dataclass(frozen=True)
class Offence:
    """One fixed text size that neither scales nor explains itself."""

    path: str
    line: int
    size: str

    def describe(self) -> str:
        return OFFENCE_TEMPLATE.format(path=self.path, line=self.line, size=self.size)


@dataclass(frozen=True)
class ScanResult:
    offences: tuple[Offence, ...]
    file_count: int


@dataclass(frozen=True)
class FixedSizeRule:
    """One call syntax that can pin a text size, and how to read its size."""

    pattern: Pattern[str]
    offending_size: Callable[[str, set[str]], Optional[str]]


def closing_parenthesis(text: str, open_index: int) -> int:
    """Index of the `)` closing the `(` at `open_index`, or -1 when unbalanced."""
    depth = 0
    for index in range(open_index, len(text)):
        character = text[index]
        if character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
            if depth == 0:
                return index
    return -1


def argument_at(call: str, start: int) -> str:
    """The argument beginning at `start`, up to the next top-level comma."""
    depth = 0
    for index in range(start, len(call)):
        character = call[index]
        if character in "([":
            depth += 1
        elif character in ")]":
            if depth == 0:
                return call[start:index].strip()
            depth -= 1
        elif character == "," and depth == 0:
            return call[start:index].strip()
    return call[start:].strip()


def argument_value(call: str, label: str) -> str:
    """The value written for `label` in a call, up to the next top-level comma."""
    return argument_at(call, call.index(label) + len(label))


def first_argument(call: str) -> str:
    """The value written first, without a label, in a call that starts at its `(`."""
    return argument_at(call, 1)


def scaled_metric_names(text: str) -> set[str]:
    """The properties declared `@ScaledMetric` in this file."""
    names: set[str] = set()
    for attribute in SCALED_METRIC_ATTRIBUTE.finditer(text):
        trailing = text[attribute.end() : attribute.end() + DECLARATION_LOOKAHEAD]
        declaration = DECLARED_PROPERTY.search(trailing)
        if declaration is not None:
            names.add(declaration.group(1))
    return names


def rooted_in_literal(expression: str) -> bool:
    """Whether an expression starts at a numeric literal, however dressed up."""
    candidate = expression.lstrip().lstrip("(").lstrip()
    if candidate[:1] in {"-", "+"}:
        candidate = candidate[1:].lstrip()
    return NUMERIC_LITERAL.match(candidate) is not None


def scales_with_text_size(expression: str, scaled_metrics: set[str]) -> bool:
    """A size scales when the value at its base is a `@ScaledMetric` in this file.

    A literal at the base (`17`, `17 * 0.62`) is fixed however it is dressed up,
    while a constant factor on a scaled value (`labelSize * 0.9`) still grows
    with the text size, so the base operand is what decides.
    """
    identifiers = IDENTIFIER.findall(expression)
    if not any(name in scaled_metrics for name in identifiers):
        return False
    return not rooted_in_literal(expression)


def labelled_size(label: str) -> Callable[[str, set[str]], Optional[str]]:
    """A rule for a call whose size is written as `label: <expression>`."""

    def offending(call: str, scaled_metrics: set[str]) -> Optional[str]:
        size = argument_value(call, label)
        if scales_with_text_size(size, scaled_metrics):
            return None
        return size

    return offending


def positional_size(call: str, scaled_metrics: set[str]) -> Optional[str]:
    """The same fixed size without its label: `.system(17)` reads positionally."""
    argument = first_argument(call)
    if not argument or LABELLED_ARGUMENT.match(argument) is not None:
        return None
    if scales_with_text_size(argument, scaled_metrics):
        return None
    return argument


def custom_size(call: str, scaled_metrics: set[str]) -> Optional[str]:
    """`Font.custom(_:size:)` only scales when told what to scale against.

    Passing a `@ScaledMetric` here still ends up fixed relative to the text
    style, so the `relativeTo:` label is what decides, not the value's origin.
    `fixedSize:` is a different promise and is left alone.
    """
    if RELATIVE_TO_LABEL.search(call) is not None:
        return None
    if SIZE_LABEL.search(call) is None:
        return None
    return argument_value(call, "size:")


# One rule per syntax, so a new way to write a fixed size is an entry here.
FIXED_SIZE_RULES: tuple[FixedSizeRule, ...] = (
    FixedSizeRule(
        pattern=re.compile(r"\.system\(\s*size:\s*"), offending_size=labelled_size("size:")
    ),
    FixedSizeRule(
        pattern=re.compile(r"systemFont\(\s*ofSize:\s*"), offending_size=labelled_size("ofSize:")
    ),
    FixedSizeRule(pattern=re.compile(r"\.system\((?!\s*size:)"), offending_size=positional_size),
    FixedSizeRule(pattern=re.compile(r"\.custom\((?!\s*fixedSize:)"), offending_size=custom_size),
)


def justification(line: str) -> Optional[str]:
    """The reason at the end of a line, or None when it carries none."""
    match = JUSTIFICATION.search(line)
    if match is None:
        return None
    reason = match.group("reason").strip()
    return reason or None


def offences_in_file(path: Path, display_path: str) -> list[Offence]:
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    scaled_metrics = scaled_metric_names(text)
    offences: list[Offence] = []
    for rule in FIXED_SIZE_RULES:
        for match in rule.pattern.finditer(text):
            open_index = match.start() + match.group(0).rindex("(")
            close_index = closing_parenthesis(text, open_index)
            call = text[open_index:] if close_index == -1 else text[open_index : close_index + 1]
            size = rule.offending_size(call, scaled_metrics)
            if size is None:
                continue
            # The justification has to sit on the line with the call, so an
            # exception is argued for where the size is written.
            line_number = text.count("\n", 0, match.start()) + 1
            if justification(lines[line_number - 1]) is not None:
                continue
            offences.append(
                Offence(path=display_path, line=line_number, size=" ".join(size.split()))
            )
    return offences


def swift_files(root: Path) -> list[Path]:
    if root.is_file():
        return [root] if root.suffix == SWIFT_SUFFIX else []
    return sorted(
        candidate
        for candidate in root.rglob(f"*{SWIFT_SUFFIX}")
        if candidate.is_file() and not any(part.startswith(".") for part in candidate.parts)
    )


def scan(paths: Sequence[str]) -> ScanResult:
    offences: list[Offence] = []
    file_count = 0
    for raw_path in paths:
        root = Path(raw_path)
        if not root.exists():
            sys.stderr.write(f"dynamic-type: no such path: {raw_path}\n")
            raise SystemExit(EXIT_USAGE)
        for path in swift_files(root):
            file_count += 1
            offences.extend(offences_in_file(path, path.as_posix()))
    offences.sort(key=lambda offence: (offence.path, offence.line))
    return ScanResult(offences=tuple(offences), file_count=file_count)


def is_count(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def is_text(value: object) -> bool:
    return isinstance(value, str) and value != ""


def is_text_list(value: object) -> bool:
    return isinstance(value, list) and value != [] and all(isinstance(item, str) for item in value)


def is_offence_list(value: object) -> bool:
    return isinstance(value, list) and all(isinstance(item, str) for item in value)


@dataclass(frozen=True)
class Field:
    """One key a self-test case must carry, and how to tell it is usable."""

    key: str
    accepts: Callable[[object], bool]
    requirement: str


COMMON_CASE_FIELDS: tuple[Field, ...] = (
    Field(key="expectExit", accepts=is_count, requirement='an integer "expectExit"'),
    Field(key="expectOffences", accepts=is_offence_list, requirement='an "expectOffences" list'),
)

SCENARIO_CASE_FIELDS: dict[str, tuple[Field, ...]] = {
    SCENARIO_SCAN: (
        Field(key="paths", accepts=is_text_list, requirement='a non-empty "paths" list'),
        Field(key="expectFiles", accepts=is_count, requirement='an integer "expectFiles"'),
    ),
    SCENARIO_CORRUPT_MANIFEST: (
        Field(key="expectMessage", accepts=is_text, requirement='an "expectMessage" string'),
    ),
}


def validated_case(case: object, position: int, cases_path: Path) -> dict:
    """One self-test case, or a `ManifestError` naming the key that is wrong."""
    if not isinstance(case, dict):
        raise ManifestError(f"self-test case {position} in {cases_path} is not an object")
    name = case.get("name")
    if not is_text(name):
        raise ManifestError(f'self-test case {position} in {cases_path} has no "name"')
    where = f'self-test case "{name}" in {cases_path}'
    scenario = case.get("scenario", SCENARIO_SCAN)
    if scenario not in SCENARIO_CASE_FIELDS:
        raise ManifestError(f'{where} declares an unknown scenario "{scenario}"')
    for field in COMMON_CASE_FIELDS + SCENARIO_CASE_FIELDS[scenario]:
        if not field.accepts(case.get(field.key)):
            raise ManifestError(f"{where} needs {field.requirement}")
    # The default is applied once, here, so every later reader has one shape.
    return {**case, "scenario": scenario}


def load_cases(directory: Path) -> list[dict]:
    """The self-test cases, read once through the only path that validates them."""
    cases_path = directory / CASES_FILE_NAME
    if not cases_path.is_file():
        raise ManifestError(f"self-test cases not found at {cases_path}")
    try:
        payload = json.loads(cases_path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, UnicodeDecodeError) as error:
        raise ManifestError(f"self-test cases at {cases_path} are not valid JSON: {error}") from error
    if not isinstance(payload, dict) or not isinstance(payload.get("cases"), list):
        raise ManifestError(f'self-test cases at {cases_path} must be an object with a "cases" list')
    declared = payload["cases"]
    if not declared:
        raise ManifestError(f"self-test cases at {cases_path} declare no cases")
    return [validated_case(case, position, cases_path) for position, case in enumerate(declared, 1)]


def refuse_manifest(error: ManifestError) -> int:
    """The one refusal path: a message a reader can act on, and the usage exit."""
    sys.stderr.write(f"dynamic-type: {error}\n")
    return EXIT_USAGE


def case_tree(workspace: Path, directory: Path, name: str) -> Path:
    """A throwaway copy of one fixture, so a run never reads the repository's files."""
    source = directory / FIXTURES_DIRECTORY_NAME / name
    if not source.is_dir():
        raise ManifestError(f'no fixture at {source} for self-test case "{name}"')
    tree = workspace / name
    shutil.copytree(source, tree)
    return tree


def run_scan_case(workspace: Path, directory: Path, case: dict) -> list[str]:
    tree = case_tree(workspace, directory, case["name"])
    result = scan([str(tree / relative) for relative in case["paths"]])
    prefix = f"{tree.as_posix()}/"
    actual = [offence.describe().replace(prefix, "") for offence in result.offences]
    expected = list(case["expectOffences"])

    problems: list[str] = []
    if actual != expected:
        problems.append(f"expected offences {expected}, got {actual}")
    if result.file_count != case["expectFiles"]:
        problems.append(f"expected {case['expectFiles']} file(s), got {result.file_count}")
    expected_exit = EXIT_OFFENCES if expected else EXIT_CLEAN
    if case["expectExit"] != expected_exit:
        problems.append(
            f"the case declares exit {case['expectExit']} but its offences mean {expected_exit}"
        )
    return problems


def run_manifest_case(workspace: Path, directory: Path, case: dict) -> list[str]:
    """A corrupted manifest is refused by the script itself, not by Python."""
    tree = case_tree(workspace, directory, case["name"])
    captured = io.StringIO()
    with contextlib.redirect_stderr(captured):
        try:
            load_cases(tree)
        except ManifestError as error:
            exit_code = refuse_manifest(error)
        else:
            return [f"expected the manifest at {tree} to be refused, but it loaded"]
    diagnostics = captured.getvalue()

    problems: list[str] = []
    if exit_code != case["expectExit"]:
        problems.append(f"expected exit {case['expectExit']}, got {exit_code}")
    expected_message = case["expectMessage"]
    if expected_message not in diagnostics:
        problems.append(f"expected message {expected_message!r}, got {diagnostics.strip()!r}")
    message = diagnostics.rstrip("\n")
    if not message or "\n" in message:
        problems.append(f"expected one line of diagnostics, got {diagnostics!r}")
    return problems


CASE_RUNNERS: dict[str, Callable[[Path, Path, dict], list[str]]] = {
    SCENARIO_SCAN: run_scan_case,
    SCENARIO_CORRUPT_MANIFEST: run_manifest_case,
}


def replay_cases(directory: Path, cases: Sequence[dict]) -> list[str]:
    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="dynamic-type-") as workspace:
        root = Path(workspace)
        for case in cases:
            problems = CASE_RUNNERS[case["scenario"]](root, directory, case)
            for problem in problems:
                failures.append(f"{case['name']}: {problem}")
    return failures


def run_self_test(directory: Path) -> int:
    try:
        cases = load_cases(directory)
        failures = replay_cases(directory, cases)
    except ManifestError as error:
        return refuse_manifest(error)

    if failures:
        for failure in failures:
            sys.stderr.write(f"dynamic-type self-test: {failure}\n")
        sys.stderr.write(f"dynamic-type self-test: {len(failures)} expectation(s) wrong\n")
        return EXIT_OFFENCES

    print(f"dynamic-type self-test: {len(cases)} cases, all expectations met.")
    return EXIT_CLEAN


def parse_arguments(argv: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--paths",
        nargs="+",
        default=[DEFAULT_PATH],
        help=f"files or directories to scan (default: {DEFAULT_PATH})",
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="replay the fixtures under scripts/tests instead of scanning the app",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str]) -> int:
    arguments = parse_arguments(argv)
    if arguments.self_test:
        return run_self_test(TESTS_DIRECTORY)

    result = scan(arguments.paths)
    if not result.offences:
        print(f"dynamic-type: no fixed text size in {result.file_count} Swift file(s).")
        return EXIT_CLEAN

    for offence in result.offences:
        print(offence.describe())
    sys.stderr.write(
        f"dynamic-type: {len(result.offences)} fixed text size(s) in "
        f"{result.file_count} Swift file(s).\n"
    )
    return EXIT_OFFENCES


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
