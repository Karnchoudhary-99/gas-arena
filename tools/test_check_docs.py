#!/usr/bin/env python3
"""Unit tests for tools/check_docs.py parsers and error paths.

Run: python3 -m unittest discover -s tools -v
"""

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_docs


CATALOG = """\
| Challenge | Vectors | Naive | Golfed | Saved | Lesson |
| --- | ---: | ---: | ---: | ---: | --- |
| Sum the array | 3 | 21,554 | 7,222 | 66% | Walk calldata |
| Count the set bits | 6 | 166,012 | 7,470 | 95% | SWAR |
"""


def write_tree(root: Path, *, count_claim: int = 2, demo_word: str = "two",
               low: int = 66, high: int = 95, libraries=("Ranking",)) -> None:
    (root / "docs").mkdir(parents=True)
    (root / "docs" / "examples.md").write_text(CATALOG, encoding="utf-8")
    flags = " \\\n  ".join(
        f"--libraries src/libraries/{name}.sol:{name}:${name.upper()}"
        for name in libraries
    )
    (root / "docs" / "deploy.md").write_text(
        f'cast call $ARENA "challengeCount()(uint256)" '
        f"--rpc-url http://127.0.0.1:8545   # {count_claim}\n"
        f"forge verify-contract $ARENA src/Arena.sol:Arena \\\n  {flags}\n",
        encoding="utf-8",
    )
    (root / "README.md").write_text(
        f"forge script script/ExamplesDemo.s.sol  # {demo_word} seeded "
        f"challenges: {low}% to {high}% saved (docs/examples.md)\n",
        encoding="utf-8",
    )
    artifact = root / "out" / "Arena.sol" / "Arena.json"
    artifact.parent.mkdir(parents=True)
    artifact.write_text(
        json.dumps(
            {
                "deployedBytecode": {
                    "linkReferences": {
                        "src/libraries/Ranking.sol": {"Ranking": [{"start": 1}]}
                    }
                }
            }
        ),
        encoding="utf-8",
    )


class ExampleRowsTest(unittest.TestCase):
    def test_parses_catalog_rows_in_order(self):
        rows = check_docs.example_rows(CATALOG)
        self.assertEqual([r["title"] for r in rows],
                         ["Sum the array", "Count the set bits"])
        self.assertEqual(rows[1]["naive"], 166012)
        self.assertEqual(rows[1]["saved"], 95)

    def test_saved_percent_floors_never_rounds_up(self):
        # 95.5% measured prints as 95% in the catalog.
        self.assertEqual(check_docs.saved_percent(166012, 7470), 95)
        self.assertEqual(check_docs.saved_percent(21554, 7222), 66)


class CatalogErrorsTest(unittest.TestCase):
    def errors_for(self, **kwargs):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_tree(root, **kwargs)
            return check_docs.catalog_errors(root)

    def test_agreeing_surfaces_pass(self):
        self.assertEqual(self.errors_for(), [])

    def test_stale_walkthrough_count_is_caught(self):
        errors = self.errors_for(count_claim=10)
        self.assertEqual(len(errors), 1)
        self.assertIn("challengeCount 10", errors[0])

    def test_stale_readme_count_is_caught(self):
        errors = self.errors_for(demo_word="nine")
        self.assertEqual(len(errors), 1)
        self.assertIn("'nine'", errors[0])

    def test_stale_saving_span_is_caught(self):
        errors = self.errors_for(high=94)
        self.assertEqual(len(errors), 1)
        self.assertIn("66% to 94%", errors[0])


class LibraryErrorsTest(unittest.TestCase):
    def errors_for(self, **kwargs):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_tree(root, **kwargs)
            return check_docs.library_errors(root)

    def test_agreeing_library_list_passes(self):
        self.assertEqual(self.errors_for(), [])

    def test_omitted_linked_library_is_caught(self):
        errors = self.errors_for(libraries=("Tags",))
        self.assertTrue(any("links Ranking" in e for e in errors))
        self.assertTrue(any("lists Tags" in e for e in errors))

    def test_missing_artifact_says_build_first(self):
        with tempfile.TemporaryDirectory() as tmp:
            errors = check_docs.library_errors(Path(tmp))
            self.assertEqual(len(errors), 1)
            self.assertIn("forge build", errors[0])


class LinkAndStubTest(unittest.TestCase):
    def test_broken_link_and_stub_marker_are_caught(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "README.md").write_text(
                "See [missing](docs/nope.md).\nTODO: finish this\n",
                encoding="utf-8",
            )
            self.assertEqual(len(check_docs.broken_links(root)), 1)
            self.assertEqual(len(check_docs.stub_markers(root)), 1)


if __name__ == "__main__":
    unittest.main()
