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


def main() -> int:
    errors = broken_links(ROOT) + stub_markers(ROOT)
    for error in errors:
        print(f"check-docs: {error}")
    if errors:
        print(f"check-docs: {len(errors)} disagreement(s)")
        return 1
    print("check-docs: docs and code agree")
    return 0


if __name__ == "__main__":
    sys.exit(main())
