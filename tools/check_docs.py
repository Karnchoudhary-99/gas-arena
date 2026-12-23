#!/usr/bin/env python3
"""Docs-consistency guard for gas-arena.

The self-review before the public flip found the same drift three
times: surfaces that *count* the bundled examples (or list the
libraries Arena links against) lagging the code they describe,
because nothing failed when they went stale. This script is the
fence. It checks, using only the standard library:

- every internal Markdown link resolves to a file that exists;
- no TODO/FIXME stub markers survive in docs, sources or tests;
- the example catalog, the deploy walkthrough and the README
  agree on how many seeded challenges there are and what they
  save;
- the `forge verify-contract` library list in docs/deploy.md is
  exactly the set of link references in the compiled Arena
  artifact (run `forge build` first).

Exit code 0 means the docs and the code agree; anything else
prints one line per disagreement and exits 1.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {".git", "lib", "out", "cache", "broadcast", "tools"}
LINK_RE = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
STUB_RE = re.compile(r"\b(TODO|FIXME)\b")


def iter_files(root: Path, suffixes: set[str]) -> list[Path]:
    """Tracked-looking files under root, skipping build/vendor dirs."""
    found = []
    for path in sorted(root.rglob("*")):
        if any(part in SKIP_DIRS for part in path.relative_to(root).parts):
            continue
        if path.is_file() and path.suffix in suffixes:
            found.append(path)
    return found


def broken_links(root: Path) -> list[str]:
    errors = []
    for md in iter_files(root, {".md"}):
        for match in LINK_RE.finditer(md.read_text(encoding="utf-8")):
            link = match.group(1).split("#")[0].strip()
            if not link or link.startswith(("http://", "https://", "mailto:")):
                continue
            if not (md.parent / link).exists():
                errors.append(f"{md.relative_to(root)}: broken link {link!r}")
    return errors


def stub_markers(root: Path) -> list[str]:
    errors = []
    for path in iter_files(root, {".md", ".sol", ".toml", ".yml"}):
        for lineno, line in enumerate(
            path.read_text(encoding="utf-8").splitlines(), start=1
        ):
            if STUB_RE.search(line):
                errors.append(
                    f"{path.relative_to(root)}:{lineno}: stub marker: {line.strip()}"
                )
    return errors


# --- example catalog agreement -------------------------------------
#
# docs/examples.md is the catalog of record: one table row per
# seeded challenge. Every other surface that states a count or a
# saving must match it, so adding a sixteenth example without
# updating the deploy walkthrough or the README fails here instead
# of misleading the next reader.

EXAMPLE_ROW_RE = re.compile(
    r"^\|\s*(?P<title>[^|]+?)\s*\|\s*(?P<vectors>\d+)\s*\|"
    r"\s*(?P<naive>[\d,]+)\s*\|\s*(?P<golfed>[\d,]+)\s*\|"
    r"\s*(?P<saved>\d+)%\s*\|",
    re.MULTILINE,
)
WORD_NUMBERS = {
    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
    "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
    "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
    "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
    "nineteen": 19, "twenty": 20,
}


def example_rows(catalog_text: str) -> list[dict]:
    """Rows of the score table in docs/examples.md, in seed order."""
    rows = []
    for match in EXAMPLE_ROW_RE.finditer(catalog_text):
        rows.append(
            {
                "title": match.group("title"),
                "vectors": int(match.group("vectors")),
                "naive": int(match.group("naive").replace(",", "")),
                "golfed": int(match.group("golfed").replace(",", "")),
                "saved": int(match.group("saved")),
            }
        )
    return rows


def saved_percent(naive: int, golfed: int) -> int:
    """Whole-percent saving, floored the way the tables print it:
    166,012 -> 7,470 is 95.5% and the catalog says 95%, never
    rounding a saving up past what was measured."""
    return int(100 * (naive - golfed) / naive)


def catalog_errors(root: Path) -> list[str]:
    errors = []
    rows = example_rows((root / "docs" / "examples.md").read_text(encoding="utf-8"))
    if not rows:
        return ["docs/examples.md: no example rows parsed"]
    for row in rows:
        actual = saved_percent(row["naive"], row["golfed"])
        if actual != row["saved"]:
            errors.append(
                f"docs/examples.md: {row['title']!r} claims {row['saved']}% "
                f"saved but {row['naive']} -> {row['golfed']} is {actual}%"
            )
        if row["golfed"] >= row["naive"]:
            errors.append(
                f"docs/examples.md: {row['title']!r} golfed score does not "
                "beat the naive score"
            )

    count = len(rows)
    deploy = (root / "docs" / "deploy.md").read_text(encoding="utf-8")
    claim = re.search(r'challengeCount\(\)\(uint256\)".*#\s*(\d+)', deploy)
    if claim is None:
        errors.append("docs/deploy.md: challengeCount expectation not found")
    elif int(claim.group(1)) != count:
        errors.append(
            f"docs/deploy.md: walkthrough expects challengeCount "
            f"{claim.group(1)} but the catalog seeds {count}"
        )

    readme = (root / "README.md").read_text(encoding="utf-8")
    demo = re.search(
        r"ExamplesDemo\.s\.sol\s+#\s*(\w+) seeded challenges: "
        r"(\d+)% to (\d+)% saved",
        readme,
    )
    if demo is None:
        errors.append("README.md: ExamplesDemo count/saving line not found")
    else:
        word, low, high = demo.group(1), int(demo.group(2)), int(demo.group(3))
        if WORD_NUMBERS.get(word) != count:
            errors.append(
                f"README.md: demo line says {word!r} seeded challenges "
                f"but the catalog seeds {count}"
            )
        savings = [row["saved"] for row in rows]
        if (low, high) != (min(savings), max(savings)):
            errors.append(
                f"README.md: demo line claims {low}% to {high}% saved but "
                f"the catalog spans {min(savings)}% to {max(savings)}%"
            )
    return errors


# --- verify-contract library list ----------------------------------
#
# docs/deploy.md tells a deployer which --libraries flags Arena's
# verification needs. That list went stale twice (three libraries
# missing, one listed that Arena does not link), so it is now
# checked against the compiled artifact's linkReferences — the
# placeholders actually present in Arena's bytecode.

VERIFY_LIBRARY_RE = re.compile(
    r"--libraries\s+src/libraries/(\w+)\.sol:(\w+):\$\w+"
)


def artifact_link_libraries(artifact: dict) -> set[str]:
    """Library names a compiled artifact carries placeholders for."""
    references = artifact.get("deployedBytecode", {}).get("linkReferences", {})
    return {name for per_file in references.values() for name in per_file}


def documented_verify_libraries(deploy_text: str) -> set[str]:
    """Library names in the deploy guide's verify-contract command.

    Only the Arena command counts: it is the first verify-contract
    block, and the per-library prose after it names libraries in
    sentences, not in --libraries flags.
    """
    names = set()
    for file_stem, contract in VERIFY_LIBRARY_RE.findall(deploy_text):
        if file_stem != contract:
            names.add(f"{file_stem}:{contract} (file/contract mismatch)")
        else:
            names.add(contract)
    return names


def library_errors(root: Path) -> list[str]:
    artifact_path = root / "out" / "Arena.sol" / "Arena.json"
    if not artifact_path.exists():
        return [
            "out/Arena.sol/Arena.json missing: run `forge build` "
            "before check-docs so the library list can be verified"
        ]
    artifact = json.loads(artifact_path.read_text(encoding="utf-8"))
    linked = artifact_link_libraries(artifact)
    documented = documented_verify_libraries(
        (root / "docs" / "deploy.md").read_text(encoding="utf-8")
    )
    errors = []
    for name in sorted(linked - documented):
        errors.append(
            f"docs/deploy.md: Arena links {name} but the "
            "verify-contract command omits it"
        )
    for name in sorted(documented - linked):
        errors.append(
            f"docs/deploy.md: verify-contract lists {name} but "
            "Arena's bytecode has no placeholder for it"
        )
    return errors


def main() -> int:
    errors = broken_links(ROOT) + stub_markers(ROOT) + catalog_errors(ROOT) + library_errors(ROOT)
    for error in errors:
        print(f"check-docs: {error}")
    if errors:
        print(f"check-docs: {len(errors)} disagreement(s)")
        return 1
    print("check-docs: docs and code agree")
    return 0


if __name__ == "__main__":
    sys.exit(main())
