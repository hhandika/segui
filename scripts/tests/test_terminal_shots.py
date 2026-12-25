"""Unit tests for scripts/docs/terminal_shots.py."""

from __future__ import annotations

from pathlib import Path
import sys
import unittest

DOCS_SCRIPTS_DIR: Path = Path(__file__).resolve().parent.parent / "docs"
if str(DOCS_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(DOCS_SCRIPTS_DIR))

import terminal_shots as shots  # noqa: E402


class ScreenTest(unittest.TestCase):
    """Tests for reading what a program draws."""

    def test_places_text_and_colors(self) -> None:
        screen = shots.Screen(10, 3)
        screen.feed("\x1b[2;3H\x1b[1;38;2;1;2;3;48;5;16mAC\x1b[0mG")
        self.assertEqual(screen.text(), "\n  ACG\n")
        self.assertEqual(
            screen.cells[1][2], ("A", "#010203", "#000000", True, False)
        )
        self.assertEqual(screen.cells[1][4][1], shots.FOREGROUND)

    def test_keeps_an_unfinished_sequence(self) -> None:
        screen = shots.Screen(4, 1)
        rest = screen.feed("A\x1b[3")
        self.assertEqual(rest, "\x1b[3")
        self.assertEqual(screen.feed(rest + "1mB"), "")
        self.assertEqual(screen.cells[0][1][1], shots.BASE_COLORS[1])

    def test_keys(self) -> None:
        self.assertEqual(shots.key_codes("ctrl+k d right"), ["\x0b", "d", "\x1b[C"])

    def test_page_escapes_text(self) -> None:
        screen = shots.Screen()
        screen.feed("<")
        page = shots.to_page(screen, "a & b")
        self.assertIn("a &amp; b", page)
        self.assertIn(">&lt;</text>", page)


class ExampleMafTest(unittest.TestCase):
    """Tests for the example MAF file."""

    def test_rows_of_a_block_line_up(self) -> None:
        for block in shots.example_maf(5).strip().split("\n\n")[1:]:
            rows = [r.split() for r in block.splitlines() if r.startswith("s")]
            self.assertTrue(rows[0][1].startswith("mm39"))
            self.assertEqual(len({len(r[6]) for r in rows}), 1)
            for row in rows:
                self.assertEqual(int(row[3]), len(row[6].replace("-", "")))


if __name__ == "__main__":
    unittest.main()
