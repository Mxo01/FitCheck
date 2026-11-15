#!/usr/bin/env python3
"""Enforce 100% line coverage on the Swift files a change touches.

The old floor measured the whole app target, which a branch could satisfy while
the one file it changed sat at zero. This gate measures the files the branch
touches, one line of output each, and passes only when every one of them is at
the standard or named in the allowlist with a reason.

Run it as CI does, from the repository root:

    python3 scripts/coverage_gate.py --base origin/main --result TestResults.xcresult
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Optional, Sequence

APP_TARGET_NAME = "FitCheck.app"
APP_SOURCE_PREFIX = "FitCheck/"
APP_SOURCE_SUFFIX = ".swift"
TEST_SOURCE_PREFIXES = ("FitCheckTests/", "FitCheckUITests/")

DEFAULT_BASE = "origin/main"
DEFAULT_RESULT_BUNDLE = Path("TestResults.xcresult")
DEFAULT_ALLOWLIST = Path("scripts/coverage-allowlist.txt")
DEFAULT_THRESHOLD = 1.0

COMMENT_PREFIX = "#"
FIELD_SEPARATOR = "\t"
SPACE_SEPARATOR = re.compile(r" {2,}")

# `xccov` reports exact 1.0 for a fully covered file, but comparing floats for
# equality is a trap worth one named tolerance.
COVERAGE_TOLERANCE = 1e-9

EXIT_FAILED = 1
EXIT_USAGE = 2


@dataclass(frozen=True)
class AllowlistEntry:
    path: str
    reason: str


@dataclass(frozen=True)
class Outcome:
    path: str
    coverage: Optional[float]
    allowlisted: Optional[AllowlistEntry]


def is_below_standard(outcome: Outcome, threshold: float) -> bool:
    """An allowlisted file passes whatever it measures; anything else must clear the bar."""
    if outcome.allowlisted is not None:
        return False
    return outcome.coverage is None or outcome.coverage + COVERAGE_TOLERANCE < threshold


def run(command: Sequence[str], working_directory: Optional[Path] = None) -> str:
    """Run a command and return its stdout, or exit with its own diagnostics."""
    result = subprocess.run(
        command,
        cwd=None if working_directory is None else str(working_directory),
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        sys.stderr.write(f"coverage gate: {' '.join(command)} failed\n{result.stderr}")
        raise SystemExit(EXIT_USAGE)
    return result.stdout


def repository_root() -> Path:
    return Path(run(["git", "rev-parse", "--show-toplevel"]).strip())


def touched_app_files(base: str, root: Path) -> list[str]:
    """The app's own Swift files the branch changes, repo-relative and sorted."""
    changed = run(
        ["git", "diff", "--name-only", "--diff-filter=ACMR", f"{base}...HEAD"],
        working_directory=root,
    ).splitlines()
    return sorted(
        path
        for path in changed
        if path.startswith(APP_SOURCE_PREFIX)
        and path.endswith(APP_SOURCE_SUFFIX)
        and not path.startswith(TEST_SOURCE_PREFIXES)
    )


def load_allowlist(path: Path) -> dict[str, AllowlistEntry]:
    """Parse `path<TAB or two spaces>reason`, rejecting anything ambiguous."""
    if not path.is_file():
        sys.stderr.write(f"coverage gate: allowlist not found at {path}\n")
        raise SystemExit(EXIT_USAGE)

    entries: dict[str, AllowlistEntry] = {}
    for number, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw_line.strip()
        if not line or line.startswith(COMMENT_PREFIX):
            continue
        fields = line.split(FIELD_SEPARATOR, 1)
        if len(fields) == 1:
            fields = SPACE_SEPARATOR.split(line, maxsplit=1)
        if len(fields) != 2:
            sys.stderr.write(f"coverage gate: {path}:{number}: expected a path and a reason\n")
            raise SystemExit(EXIT_USAGE)

        source_path, reason = fields[0].strip(), fields[1].strip()
        if not source_path.startswith(APP_SOURCE_PREFIX) or not source_path.endswith(
            APP_SOURCE_SUFFIX
        ):
            sys.stderr.write(
                f"coverage gate: {path}:{number}: {source_path} is not a path under "
                f"{APP_SOURCE_PREFIX}\n"
            )
            raise SystemExit(EXIT_USAGE)
        if not reason:
            sys.stderr.write(
                f"coverage gate: {path}:{number}: {source_path} has no reason; an exclusion "
                "without one is a silent gap\n"
            )
            raise SystemExit(EXIT_USAGE)
        if source_path in entries:
            sys.stderr.write(f"coverage gate: {path}:{number}: {source_path} is listed twice\n")
            raise SystemExit(EXIT_USAGE)
        entries[source_path] = AllowlistEntry(path=source_path, reason=reason)
    return entries


def relative_source_path(absolute_path: str, root: Path, known: Sequence[str]) -> Optional[str]:
    """Map a path from the coverage report to a repo-relative source path."""
    relative = Path(os.path.relpath(absolute_path, root)).as_posix()
    if not relative.startswith(os.pardir):
        return relative
    # The result bundle may have been produced in a different checkout, so fall
    # back to the source path the report's path ends with.
    for candidate in known:
        if absolute_path.endswith("/" + candidate):
            return candidate
    return None


def app_coverage(result_bundle: Path, root: Path, known: Sequence[str]) -> dict[str, float]:
    """Line coverage per app source file, keyed by repo-relative path."""
    if not result_bundle.exists():
        sys.stderr.write(f"coverage gate: no result bundle at {result_bundle}\n")
        raise SystemExit(EXIT_USAGE)

    report = json.loads(
        run(["xcrun", "xccov", "view", "--report", "--json", str(result_bundle)])
    )
    app_targets = [target for target in report["targets"] if target["name"] == APP_TARGET_NAME]
    if not app_targets:
        sys.stderr.write(
            f"coverage gate: {result_bundle} carries no {APP_TARGET_NAME} target; "
            "was the run built with -enableCodeCoverage YES?\n"
        )
        raise SystemExit(EXIT_USAGE)

    coverage: dict[str, float] = {}
    for entry in app_targets[0]["files"]:
        path = relative_source_path(entry["path"], root, known)
        if path is not None:
            coverage[path] = float(entry["lineCoverage"])
    return coverage


def percentage(value: float) -> str:
    return f"{value * 100:.1f}%"


def describe(outcome: Outcome, threshold: float) -> str:
    if outcome.allowlisted is not None:
        return f"ALLOWLISTED ({outcome.allowlisted.reason}) {outcome.path}"
    if outcome.coverage is None:
        return f"FAIL no coverage entry {outcome.path}"
    status = "OK" if outcome.coverage + COVERAGE_TOLERANCE >= threshold else "FAIL"
    return f"{status} {percentage(outcome.coverage)} {outcome.path}"


def failure_report(outcomes: Sequence[Outcome], threshold: float, allowlist: Path) -> str:
    failing = [outcome for outcome in outcomes if is_below_standard(outcome, threshold)]
    lines = [
        "",
        f"Coverage gate failed: {len(failing)} of {len(outcomes)} touched file(s) below the "
        f"{percentage(threshold)} standard.",
        "",
    ]
    for outcome in failing:
        if outcome.coverage is None:
            lines.append(
                f"{outcome.path} has no entry in the coverage report for {APP_TARGET_NAME}."
            )
            lines.append(
                "  It is not compiled into the app target, or it has no executable lines, so "
                "its coverage cannot be measured."
            )
            lines.append(
                f"  The only way past this check is a line in {allowlist} that says which."
            )
        else:
            lines.append(
                f"{outcome.path} is at {percentage(outcome.coverage)}, below the "
                f"{percentage(threshold)} standard."
            )
            lines.append(
                "  Add tests until it reaches the standard. If it genuinely cannot be reached "
                f"from the unit target, add it to {allowlist} with the reason."
            )
        lines.append("")
    return "\n".join(lines)


def rebuilt_allowlist_notes(outcomes: Sequence[Outcome], threshold: float) -> list[str]:
    """Allowlisted files that have since reached the standard, so the line can go."""
    notes = []
    for outcome in outcomes:
        if outcome.allowlisted is None or outcome.coverage is None:
            continue
        if outcome.coverage + COVERAGE_TOLERANCE >= threshold:
            notes.append(
                f"Note: {outcome.path} is at {percentage(outcome.coverage)}; "
                "its allowlist line can be removed."
            )
    return notes


def parse_arguments(argv: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--base",
        default=DEFAULT_BASE,
        help=f"git ref the branch is compared against (default: {DEFAULT_BASE})",
    )
    parser.add_argument(
        "--result",
        default=str(DEFAULT_RESULT_BUNDLE),
        help=f"result bundle with per-file coverage (default: {DEFAULT_RESULT_BUNDLE})",
    )
    parser.add_argument(
        "--allowlist",
        default=str(DEFAULT_ALLOWLIST),
        help=f"allowlist of accepted gaps (default: {DEFAULT_ALLOWLIST})",
    )
    parser.add_argument(
        "--threshold",
        default=DEFAULT_THRESHOLD,
        type=float,
        help=f"line coverage a touched file must reach, as a fraction (default: {DEFAULT_THRESHOLD})",
    )
    arguments = parser.parse_args(argv)
    if not 0.0 < arguments.threshold <= 1.0:
        parser.error("--threshold must be greater than 0 and at most 1")
    return arguments


def main(argv: Sequence[str]) -> int:
    arguments = parse_arguments(argv)
    root = repository_root()
    touched = touched_app_files(arguments.base, root)

    if not touched:
        print(
            "Coverage gate: no Swift files under "
            f"{APP_SOURCE_PREFIX} differ from {arguments.base}, so there is nothing to "
            "measure. Pass."
        )
        return 0

    allowlist = load_allowlist(Path(arguments.allowlist))
    coverage = app_coverage(Path(arguments.result), root, touched)

    outcomes = [
        Outcome(path=path, coverage=coverage.get(path), allowlisted=allowlist.get(path))
        for path in touched
    ]

    print(
        f"Coverage gate: {len(outcomes)} touched file(s) against {arguments.base}, "
        f"standard {percentage(arguments.threshold)}."
    )
    for outcome in outcomes:
        print(describe(outcome, arguments.threshold))

    failing = [outcome for outcome in outcomes if is_below_standard(outcome, arguments.threshold)]
    if failing:
        print(failure_report(outcomes, arguments.threshold, Path(arguments.allowlist)))
        return EXIT_FAILED

    allowlisted = sum(1 for outcome in outcomes if outcome.allowlisted is not None)
    print(
        f"Pass: {len(outcomes) - allowlisted} file(s) at the standard, "
        f"{allowlisted} allowlisted."
    )
    for note in rebuilt_allowlist_notes(outcomes, arguments.threshold):
        print(note)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
